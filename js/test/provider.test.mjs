import assert from "node:assert/strict";
import test from "node:test";

import { createProvider } from "../src/provider.js";

const config = {
  service: { name: "web", version: "1", environment: "production" },
  exporter: {
    endpoint: "https://collector.example/v1/traces",
    headers: { "X-Public": "token" },
    timeoutMs: 5000,
  },
  tracing: { sampleRatio: 0.1 },
};

class FakeExporter {
  constructor(options) {
    this.options = options;
  }
}

class FakeProcessor {
  constructor(exporter, options) {
    this.exporter = exporter;
    this.options = options;
  }
}

class FakeProvider {
  constructor(options) {
    this.options = options;
  }
  getTracer() {
    return { fake: true };
  }
  async shutdown() {}
}

test("creates a bounded batch provider and registers once", () => {
  const trace = { setGlobalTracerProvider: () => true };
  const propagation = { setGlobalPropagator: () => true };
  const result = createProvider(config, {
    OTLPTraceExporter: FakeExporter,
    BatchSpanProcessor: FakeProcessor,
    WebTracerProvider: FakeProvider,
    trace,
    propagation,
    propagator: { inject() {} },
  });
  const processor = result.provider.options.spanProcessors[0];
  assert.equal(processor.options.maxQueueSize, 512);
  assert.equal(processor.options.maxExportBatchSize, 64);
  assert.equal(processor.options.disableAutoFlushOnDocumentHide, true);
  assert.equal(processor.exporter.delegate.options.url, config.exporter.endpoint);
  processor.exporter.delegate.export = (spans, callback) => callback({ code: 0 });
  processor.exporter.export([{}, {}], () => {});
  assert.equal(result.exportCounters.success, 2);
});

test("does not silently override an existing provider", () => {
  assert.throws(
    () =>
      createProvider(config, {
        OTLPTraceExporter: FakeExporter,
        BatchSpanProcessor: FakeProcessor,
        WebTracerProvider: FakeProvider,
        trace: { setGlobalTracerProvider: () => false },
        propagation: { setGlobalPropagator: () => true },
        propagator: { inject() {} },
      }),
    /global_provider_conflict/,
  );
});
