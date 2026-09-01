import {
  ROOT_CONTEXT,
  SpanKind,
  SpanStatusCode,
  trace,
} from "@opentelemetry/api";

const BUILT_INS = new Set([
  "funicular.boot",
  "funicular.navigation",
  "funicular.component.mount",
  "funicular.component.hydrate",
  "funicular.component.update",
  "funicular.component.render",
  "funicular.vdom.diff",
  "funicular.dom.patch",
  "funicular.events.rebind",
  "funicular.http.request",
  "funicular.ssr.render",
  "funicular.hydration.fallback",
  "funicular.error",
]);
const FORBIDDEN_KEYS = new Set([
  "__proto__",
  "constructor",
  "prototype",
  "url.full",
  "http.url",
  "http.target",
  "db.statement",
  "user.id",
  "enduser.id",
]);
const FORBIDDEN_SEGMENTS = new Set([
  "authorization",
  "body",
  "cookie",
  "password",
  "props",
  "query",
  "secret",
  "sql",
  "state",
  "token",
  "url",
  "user",
  "enduser",
  "tenant",
]);
const ALLOWED_HEADERS = new Set(["traceparent", "tracestate"]);
const COARSE_SPANS = new Set([
  "funicular.boot",
  "funicular.navigation",
  "funicular.http.request",
  "funicular.hydration.fallback",
  "funicular.error",
]);
const COMPONENT_SPANS = new Set([
  "funicular.component.mount",
  "funicular.component.hydrate",
  "funicular.component.update",
]);

export class FunicularOtelBridge {
  constructor({ tracer, provider, propagator, exportCounters, config, clock = () => Date.now(), location }) {
    this.tracer = tracer;
    this.provider = provider;
    this.propagator = propagator;
    this.config = config;
    this.clock = clock;
    this.location = location || globalThis.location;
    this.exportCounters = exportCounters || { success: 0, failure: 0 };
    this.active = new Map();
    this.nextToken = 1;
    this.closed = false;
    this.stopLifecycle = null;
    this.counters = {
      started: 0,
      ended: 0,
      dropped: 0,
      stale: 0,
      unknownEnd: 0,
      invalidAttributes: 0,
      propagationAllowed: 0,
      propagationDenied: 0,
      exportFailures: 0,
    };
  }

  ready() {
    return !this.closed;
  }

  startSpan(name, parentToken, attributes, kind = "INTERNAL") {
    if (this.closed || !this.allowedSpan(name)) {
      this.counters.dropped += 1;
      return null;
    }
    this.cleanupStale();
    if (this.active.size >= this.config.tracing.maxActiveSpans) {
      this.counters.dropped += 1;
      return null;
    }
    const parent = parentToken == null ? null : this.active.get(Number(parentToken));
    const parentContext = parent?.context || ROOT_CONTEXT;
    const span = this.tracer.startSpan(
      name,
      {
        attributes: this.sanitizeAttributes(attributes),
        kind: kind === "CLIENT" ? SpanKind.CLIENT : SpanKind.INTERNAL,
      },
      parentContext,
    );
    const token = this.allocateToken();
    this.active.set(token, {
      span,
      context: trace.setSpan(parentContext, span),
      startedAt: this.clock(),
    });
    this.counters.started += 1;
    return token;
  }

  endSpan(token, attributes, status = "ok", error = null) {
    const entry = this.active.get(Number(token));
    if (!entry) {
      this.counters.unknownEnd += 1;
      return false;
    }
    this.active.delete(Number(token));
    for (const [key, value] of Object.entries(this.sanitizeAttributes(attributes))) {
      entry.span.setAttribute(key, value);
    }
    const errorType = sanitizeErrorType(error?.type);
    if (errorType) entry.span.setAttribute("error.type", errorType);
    if (this.config.privacy.recordErrorMessage && typeof error?.message === "string") {
      entry.span.setAttribute("exception.message", error.message.slice(0, 256));
    }
    if (this.config.privacy.recordErrorStack && typeof error?.stack === "string") {
      entry.span.setAttribute("exception.stacktrace", error.stack.slice(0, 1024));
    }
    entry.span.setStatus({
      code: status === "error" || errorType ? SpanStatusCode.ERROR : SpanStatusCode.OK,
    });
    entry.span.end();
    this.counters.ended += 1;
    return true;
  }

  addEvent(token, name, attributes) {
    const entry = this.active.get(Number(token));
    if (!entry || !BUILT_INS.has(name)) return false;
    entry.span.addEvent(name, this.sanitizeAttributes(attributes));
    return true;
  }

  inject(token, rawUrl) {
    const entry = this.active.get(Number(token));
    if (!entry) return this.denyPropagation();
    const url = this.allowedUrl(rawUrl);
    if (!url) return this.denyPropagation();
    const carrier = Object.create(null);
    this.propagator.inject(entry.context, carrier, {
      set(target, key, value) {
        target[String(key).toLowerCase()] = String(value);
      },
    });
    const result = Object.create(null);
    for (const [key, value] of Object.entries(carrier)) {
      if (ALLOWED_HEADERS.has(key.toLowerCase())) result[key.toLowerCase()] = String(value);
    }
    this.counters.propagationAllowed += 1;
    return result;
  }

  forceFlush() {
    if (this.closed) return Promise.resolve(false);
    return this.providerCall("forceFlush")
      .then(() => true)
      .catch(() => {
        this.counters.exportFailures += 1;
        return false;
      });
  }

  shutdown() {
    if (this.closed) return Promise.resolve(true);
    this.closed = true;
    this.stopLifecycle?.();
    this.stopLifecycle = null;
    for (const entry of this.active.values()) {
      try {
        entry.span.setStatus({ code: SpanStatusCode.ERROR });
        entry.span.end();
      } catch {
        // Best effort during unload.
      }
    }
    this.active.clear();
    return this.providerCall("shutdown")
      .then(() => true)
      .catch(() => {
        this.counters.exportFailures += 1;
        return false;
      });
  }

  diagnostics() {
    return {
      ready: this.ready(),
      state: this.closed ? "shutdown" : "ready",
      provider_mode: "standalone",
      detail_level: this.config.tracing.detailLevel,
      record_error_message: this.config.privacy.recordErrorMessage,
      record_error_stack: this.config.privacy.recordErrorStack,
      active_span_count: this.active.size,
      export_success_count: this.exportCounters.success,
      export_failure_count: this.exportCounters.failure + this.counters.exportFailures,
      ...this.counters,
    };
  }

  cleanupStale() {
    const cutoff = this.clock() - this.config.tracing.maxSpanAgeMs;
    for (const [token, entry] of this.active) {
      if (entry.startedAt > cutoff) continue;
      this.active.delete(token);
      try {
        entry.span.setStatus({ code: SpanStatusCode.ERROR });
        entry.span.end();
      } catch {
        // A stale third-party span must not break cleanup.
      }
      this.counters.stale += 1;
    }
  }

  sanitizeAttributes(input) {
    const result = Object.create(null);
    if (!isPlainObject(input)) {
      if (input != null) this.counters.invalidAttributes += 1;
      return result;
    }
    for (const [key, value] of Object.entries(input)) {
      if (Object.keys(result).length >= 24) break;
      if (key.length > 64 || forbiddenAttributeKey(key, value)) {
        this.counters.invalidAttributes += 1;
        continue;
      }
      if (typeof value === "string") result[key] = value.slice(0, 256);
      else if (typeof value === "boolean") result[key] = value;
      else if (typeof value === "number" && Number.isFinite(value)) result[key] = value;
      else this.counters.invalidAttributes += 1;
    }
    return result;
  }

  allowedUrl(rawUrl) {
    let url;
    try {
      url = new URL(String(rawUrl), this.location?.href);
    } catch {
      return null;
    }
    if (!["http:", "https:"].includes(url.protocol) || url.username || url.password) return null;
    if (this.config.propagation.sameOrigin && url.origin === this.location?.origin) return url;
    return this.config.propagation.origins.includes(url.origin) ? url : null;
  }

  allocateToken() {
    while (this.active.has(this.nextToken) || this.nextToken <= 0) {
      this.nextToken = this.nextToken >= Number.MAX_SAFE_INTEGER ? 1 : this.nextToken + 1;
    }
    const token = this.nextToken;
    this.nextToken = token >= Number.MAX_SAFE_INTEGER ? 1 : token + 1;
    return token;
  }

  allowedSpan(name) {
    if (!BUILT_INS.has(name) || name === "funicular.ssr.render") return false;
    if (COARSE_SPANS.has(name)) return true;
    if (this.config.tracing.detailLevel === "verbose") return true;
    return this.config.tracing.detailLevel === "component" && COMPONENT_SPANS.has(name);
  }

  denyPropagation() {
    this.counters.propagationDenied += 1;
    return Object.create(null);
  }

  providerCall(method) {
    try {
      return Promise.resolve(this.provider[method]());
    } catch (error) {
      return Promise.reject(error);
    }
  }
}

export function publicBridge(bridge) {
  return Object.freeze({
    version: 1,
    ready: () => bridge.ready(),
    startSpan: (...args) => bridge.startSpan(...args),
    endSpan: (...args) => bridge.endSpan(...args),
    addEvent: (...args) => bridge.addEvent(...args),
    inject: (...args) => bridge.inject(...args),
    forceFlush: () => bridge.forceFlush(),
    shutdown: () => bridge.shutdown(),
    diagnostics: () => bridge.diagnostics(),
  });
}

function sanitizeErrorType(value) {
  return typeof value === "string" && /^[A-Za-z][A-Za-z0-9_:]{0,127}$/.test(value)
    ? value
    : null;
}

function isPlainObject(value) {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const prototype = Object.getPrototypeOf(value);
  return prototype === Object.prototype || prototype === null;
}

function forbiddenAttributeKey(key, value) {
  const lower = key.toLowerCase();
  const segments = lower.split(/[.\-_/:]/);
  const forbidden = FORBIDDEN_KEYS.has(lower) ||
    ["url", "user", "enduser", "tenant"].includes(segments[0]) ||
    segments.some((part) => FORBIDDEN_SEGMENTS.has(part));
  return forbidden && !(lower.endsWith("_count") && typeof value === "number" && Number.isFinite(value));
}
