const DETAIL_LEVELS = new Set(["coarse", "component", "verbose"]);
const HEADER_NAME = /^[!#$%&'*+.^_`|~0-9A-Za-z-]+$/;
const FORBIDDEN_KEYS = new Set(["__proto__", "constructor", "prototype"]);

export class ConfigurationError extends Error {
  constructor(code) {
    super(`Funicular OpenTelemetry configuration error: ${code}`);
    this.name = "ConfigurationError";
    this.code = code;
  }
}
export function readConfiguration(documentObject = globalThis.document) {
  const element = documentObject?.querySelector?.(
    'meta[name="funicular-opentelemetry-config"]',
  );
  if (!element) throw new ConfigurationError("missing_config");
  const encoded = String(element.getAttribute("content") || "");
  if (!encoded || encoded.length > 8192) {
    throw new ConfigurationError("invalid_config_size");
  }
  try {
    const base64 = encoded.replace(/-/g, "+").replace(/_/g, "/");
    const padding = "=".repeat((4 - (base64.length % 4)) % 4);
    const bytes = Uint8Array.from(atob(base64 + padding), (c) => c.charCodeAt(0));
    return JSON.parse(new TextDecoder().decode(bytes));
  } catch {
    throw new ConfigurationError("invalid_config_encoding");
  }
}

export function validateConfiguration(input, locationObject = globalThis.location) {
  if (!isPlainObject(input) || input.schema_version !== 1) {
    throw new ConfigurationError("unsupported_schema");
  }
  if (input.enabled !== true || input.mode !== "standalone") {
    throw new ConfigurationError("unsupported_mode");
  }

  const service = requireObject(input.service, "invalid_service");
  const exporter = requireObject(input.exporter, "invalid_exporter");
  const tracing = requireObject(input.tracing, "invalid_tracing");
  const propagation = requireObject(input.propagation, "invalid_propagation");
  const privacy = requireObject(input.privacy, "invalid_privacy");

  const serviceName = boundedString(service.name, 1, 128, "invalid_service_name");
  const environment = optionalString(service.environment, 128, "invalid_environment");
  const endpoint = parseEndpoint(exporter.endpoint, environment);
  const headers = validateHeaders(exporter.public_headers);
  const timeoutMs = boundedInteger(exporter.timeout_ms, 100, 60000, "invalid_timeout");
  const sampleRatio = Number(tracing.sample_ratio);
  if (!Number.isFinite(sampleRatio) || sampleRatio < 0 || sampleRatio > 1) {
    throw new ConfigurationError("invalid_sample_ratio");
  }
  if (!DETAIL_LEVELS.has(tracing.detail_level)) {
    throw new ConfigurationError("invalid_detail_level");
  }
  const maxActiveSpans = boundedInteger(
    tracing.max_active_spans,
    16,
    10000,
    "invalid_max_active_spans",
  );
  const maxSpanAgeMs = boundedInteger(
    tracing.max_span_age_ms,
    1000,
    3600000,
    "invalid_max_span_age",
  );
  const origins = Array.isArray(propagation.origins)
    ? [...new Set(propagation.origins.map(normalizeOrigin))]
    : (() => {
        throw new ConfigurationError("invalid_origins");
      })();

  return {
    schemaVersion: 1,
    mode: "standalone",
    service: {
      name: serviceName,
      version: optionalString(service.version, 128, "invalid_service_version"),
      environment,
    },
    exporter: { endpoint, headers, timeoutMs },
    tracing: {
      sampleRatio,
      detailLevel: tracing.detail_level,
      maxActiveSpans,
      maxSpanAgeMs,
    },
    propagation: {
      sameOrigin: propagation.same_origin === true,
      origins,
      pageOrigin: locationObject?.origin || null,
    },
    privacy: {
      recordErrorMessage: privacy.record_error_message === true,
      recordErrorStack: privacy.record_error_stack === true,
      baggage: false,
    },
  };
}

function parseEndpoint(value, environment) {
  let url;
  try {
    url = new URL(String(value));
  } catch {
    throw new ConfigurationError("invalid_endpoint");
  }
  if (url.username || url.password || url.search || url.hash) {
    throw new ConfigurationError("unsafe_endpoint");
  }
  const localhost = ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname);
  const development = environment === "development" || environment === "test";
  if (url.protocol !== "https:" && !(url.protocol === "http:" && localhost && development)) {
    throw new ConfigurationError("endpoint_requires_https");
  }
  return url.href;
}

function validateHeaders(input) {
  if (!isPlainObject(input)) throw new ConfigurationError("invalid_public_headers");
  const entries = Object.entries(input);
  if (entries.length > 16) throw new ConfigurationError("too_many_public_headers");
  const result = Object.create(null);
  for (const [key, rawValue] of entries) {
    const value = String(rawValue ?? "");
    if (
      FORBIDDEN_KEYS.has(key) ||
      key.length > 128 ||
      !HEADER_NAME.test(key) ||
      !value ||
      value.length > 1024 ||
      /[\r\n]/.test(value)
    ) {
      throw new ConfigurationError("invalid_public_header");
    }
    result[key] = value;
  }
  return result;
}

function normalizeOrigin(value) {
  const text = String(value);
  if (text.includes("*")) throw new ConfigurationError("origin_wildcard");
  let url;
  try {
    url = new URL(text);
  } catch {
    throw new ConfigurationError("invalid_origin");
  }
  if (
    !["http:", "https:"].includes(url.protocol) ||
    url.username ||
    url.password ||
    (url.pathname !== "/" && url.pathname !== "") ||
    url.search ||
    url.hash
  ) {
    throw new ConfigurationError("invalid_origin");
  }
  return url.origin;
}

function boundedString(value, min, max, code) {
  if (typeof value !== "string" || value.length < min || value.length > max) {
    throw new ConfigurationError(code);
  }
  return value;
}

function optionalString(value, max, code) {
  if (value == null) return null;
  return boundedString(value, 0, max, code);
}

function boundedInteger(value, min, max, code) {
  if (!Number.isInteger(value) || value < min || value > max) {
    throw new ConfigurationError(code);
  }
  return value;
}

function requireObject(value, code) {
  if (!isPlainObject(value)) throw new ConfigurationError(code);
  return value;
}

function isPlainObject(value) {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const prototype = Object.getPrototypeOf(value);
  return prototype === Object.prototype || prototype === null;
}
