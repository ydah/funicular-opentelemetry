import assert from "node:assert/strict";
import test from "node:test";

import { FunicularOtelBridge, publicBridge } from "../src/bridge.js";

class FakeSpan {
  constructor(name) {
    this.name = name;
    this.attributes = {};
    this.events = [];
    this.ended = false;
  }
  setAttribute(key, value) {
    this.attributes[key] = value;
  }
  setStatus(status) {
    this.status = status;
  }
  addEvent(name, attributes) {
    this.events.push([name, attributes]);
  }
  end() {
    this.ended = true;
  }
  spanContext() {
    return { traceId: "0".repeat(32), spanId: "1".repeat(16), traceFlags: 1 };
  }
}

class FakeTracer {
  constructor() {
    this.starts = [];
  }
  startSpan(name, options, parentContext) {
    const span = new FakeSpan(name);
    this.starts.push({ name, options, parentContext, span });
    return span;
  }
}

function config(overrides = {}) {
  return {
    tracing: { maxActiveSpans: 16, maxSpanAgeMs: 1000, detailLevel: "verbose" },
    propagation: {
      sameOrigin: true,
      origins: ["https://api.example"],
      pageOrigin: "https://web.example",
    },
    privacy: { recordErrorMessage: false, recordErrorStack: false },
    ...overrides,
  };
}

function setup(options = {}) {
  const tracer = new FakeTracer();
  const provider = {
    forceFlush: async () => {},
    shutdown: async () => {},
  };
  const propagator = {
    inject(_context, carrier, setter) {
      setter.set(carrier, "traceparent", "00-a-b-01");
      setter.set(carrier, "baggage", "denied");
    },
  };
  let now = options.now ?? 0;
  const bridge = new FunicularOtelBridge({
    tracer,
    provider,
    propagator,
    config: options.config || config(),
    clock: () => now,
    location: { href: "https://web.example/page", origin: "https://web.example" },
  });
  return { bridge, tracer, provider, setNow: (value) => (now = value) };
}

test("keeps explicit parent context", () => {
  const { bridge, tracer } = setup();
  const parent = bridge.startSpan("funicular.navigation", null, {}, "INTERNAL");
  bridge.startSpan("funicular.http.request", parent, {}, "CLIENT");
  assert.equal(tracer.starts[1].parentContext, bridge.active.get(parent).context);
});

test("bounds active tokens and handles double end", () => {
  const bounded = config();
  bounded.tracing.maxActiveSpans = 2;
  const { bridge } = setup({ config: bounded });
  const first = bridge.startSpan("funicular.boot", null, {}, "INTERNAL");
  bridge.startSpan("funicular.navigation", null, {}, "INTERNAL");
  assert.equal(bridge.startSpan("funicular.http.request", null, {}, "CLIENT"), null);
  assert.equal(bridge.endSpan(first, {}, "ok", null), true);
  assert.equal(bridge.endSpan(first, {}, "ok", null), false);
  assert.equal(bridge.diagnostics().unknownEnd, 1);
});

test("cleans stale spans with a fake clock", () => {
  const { bridge, setNow } = setup();
  const token = bridge.startSpan("funicular.boot", null, {}, "INTERNAL");
  setNow(1001);
  bridge.cleanupStale();
  assert.equal(bridge.active.has(token), false);
  assert.equal(bridge.diagnostics().stale, 1);
});

test("adds events and redacts error messages by default", () => {
  const { bridge } = setup();
  const token = bridge.startSpan("funicular.component.update", null, {}, "INTERNAL");
  assert.equal(bridge.addEvent(token, "funicular.vdom.diff", { count: 1 }), true);
  assert.equal(
    bridge.endSpan(token, {}, "error", { type: "RuntimeError", message: "private" }),
    true,
  );
  const span = bridge.tracer.starts[0].span;
  assert.equal(span.attributes["error.type"], "RuntimeError");
  assert.equal(span.attributes["exception.message"], undefined);
});

test("revalidates attributes and blocks prototype keys", () => {
  const { bridge } = setup();
  const attributes = Object.create(null);
  attributes.valid = "x".repeat(500);
  attributes.constructor = "pollution";
  attributes.nan = Number.NaN;
  attributes.state = "private";
  attributes.state_secret = "private";
  attributes["props-secret"] = "private";
  attributes.raw_url = "https://private.example/";
  attributes.secret_count = "private";
  attributes["http.request.body"] = "private";
  attributes.token_count = 2;
  const clean = bridge.sanitizeAttributes(attributes);
  assert.equal(clean.valid.length, 256);
  assert.equal(clean.constructor, undefined);
  assert.equal(clean.nan, undefined);
  assert.equal(clean.state, undefined);
  assert.equal(clean.state_secret, undefined);
  assert.equal(clean["props-secret"], undefined);
  assert.equal(clean.raw_url, undefined);
  assert.equal(clean.secret_count, undefined);
  assert.equal(clean["http.request.body"], undefined);
  assert.equal(clean.token_count, 2);
});

test("propagates only to same or exact allowed origins", () => {
  const { bridge } = setup();
  const token = bridge.startSpan("funicular.http.request", null, {}, "CLIENT");
  assert.equal(bridge.inject(token, "/orders").traceparent, "00-a-b-01");
  assert.equal(bridge.inject(token, "https://api.example/orders").traceparent, "00-a-b-01");
  assert.deepEqual(Object.keys(bridge.inject(token, "https://api.example.evil/orders")), []);
  assert.deepEqual(Object.keys(bridge.inject(token, "https://user:pass@api.example/orders")), []);
  assert.deepEqual(Object.keys(bridge.inject(token, "http://[malformed")), []);
  assert.equal(bridge.inject(token, "/orders").baggage, undefined);
  assert.doesNotMatch(JSON.stringify(bridge.diagnostics()), /orders|api\.example/);
});

test("shutdown is idempotent and public API hides SDK objects", async () => {
  const { bridge } = setup();
  bridge.startSpan("funicular.boot", null, {}, "INTERNAL");
  const api = publicBridge(bridge);
  assert.equal(api.provider, undefined);
  assert.equal(await api.shutdown(), true);
  assert.equal(await api.shutdown(), true);
  assert.equal(api.ready(), false);
});

test("contains synchronous provider failures", async () => {
  const { bridge, provider } = setup();
  provider.forceFlush = () => { throw new Error("private flush failure"); };
  assert.equal(await bridge.forceFlush(), false);
  provider.shutdown = () => { throw new Error("private shutdown failure"); };
  assert.equal(await bridge.shutdown(), false);
  assert.equal(bridge.diagnostics().export_failure_count, 2);
});

test("diagnostics expose policy but not endpoint or public headers", () => {
  const configured = config({
    exporter: { endpoint: "https://secret.example", headers: { Authorization: "secret" } },
  });
  const { bridge } = setup({ config: configured });
  const diagnostics = JSON.stringify(bridge.diagnostics());
  assert.match(diagnostics, /detail_level/);
  assert.doesNotMatch(diagnostics, /secret|Authorization/);
});

test("unknown custom spans are dropped", () => {
  const { bridge } = setup();
  assert.equal(bridge.startSpan("custom.secret", null, {}, "INTERNAL"), null);
});

test("reapplies detail filtering at the JavaScript boundary", () => {
  const coarse = config();
  coarse.tracing.detailLevel = "coarse";
  const { bridge } = setup({ config: coarse });
  assert.equal(bridge.startSpan("funicular.component.update", null, {}, "INTERNAL"), null);
  assert.ok(bridge.startSpan("funicular.navigation", null, {}, "INTERNAL"));
});
