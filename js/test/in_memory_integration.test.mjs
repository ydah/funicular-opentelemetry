import assert from "node:assert/strict";
import test from "node:test";

import {
  BasicTracerProvider,
  InMemorySpanExporter,
  SimpleSpanProcessor,
} from "@opentelemetry/sdk-trace-base";
import { W3CTraceContextPropagator } from "@opentelemetry/core";

import { FunicularOtelBridge } from "../src/bridge.js";

test("exports parented spans through the official in-memory SDK", async () => {
  const exporter = new InMemorySpanExporter();
  const provider = new BasicTracerProvider({
    spanProcessors: [new SimpleSpanProcessor(exporter)],
  });
  const bridge = new FunicularOtelBridge({
    tracer: provider.getTracer("test"),
    provider,
    propagator: new W3CTraceContextPropagator(),
    config: {
      tracing: { maxActiveSpans: 16, maxSpanAgeMs: 1000 },
      propagation: { sameOrigin: true, origins: [] },
      privacy: { recordErrorMessage: false, recordErrorStack: false },
    },
    location: { href: "https://web.example/", origin: "https://web.example" },
  });

  const parent = bridge.startSpan("funicular.navigation", null, {}, "INTERNAL");
  const child = bridge.startSpan(
    "funicular.http.request",
    parent,
    { "http.request.method": "GET" },
    "CLIENT",
  );
  assert.match(bridge.inject(child, "/orders").traceparent, /^00-[0-9a-f]{32}-[0-9a-f]{16}-0[01]$/);
  bridge.endSpan(child, { "http.response.status_code": 200 }, "ok", null);
  bridge.endSpan(parent, {}, "ok", null);
  await bridge.forceFlush();

  const spans = exporter.getFinishedSpans();
  assert.equal(spans.length, 2);
  const exportedChild = spans.find((span) => span.name === "funicular.http.request");
  const exportedParent = spans.find((span) => span.name === "funicular.navigation");
  assert.equal(exportedChild.spanContext().traceId, exportedParent.spanContext().traceId);
  assert.equal(exportedChild.parentSpanContext.spanId, exportedParent.spanContext().spanId);
  assert.equal(exportedChild.attributes["http.response.status_code"], 200);

  await bridge.shutdown();
});
