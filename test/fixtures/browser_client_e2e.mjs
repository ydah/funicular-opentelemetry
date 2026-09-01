import {
  BasicTracerProvider,
  InMemorySpanExporter,
  SimpleSpanProcessor,
} from "@opentelemetry/sdk-trace-base";
import { W3CTraceContextPropagator } from "@opentelemetry/core";

import { FunicularOtelBridge } from "../../js/src/bridge.js";

const exporter = new InMemorySpanExporter();
const provider = new BasicTracerProvider({
  spanProcessors: [new SimpleSpanProcessor(exporter)],
});
const bridge = new FunicularOtelBridge({
  tracer: provider.getTracer("browser-e2e"),
  provider,
  propagator: new W3CTraceContextPropagator(),
  config: {
    tracing: { detailLevel: "coarse", maxActiveSpans: 16, maxSpanAgeMs: 1000 },
    propagation: { sameOrigin: true, origins: [] },
    privacy: { recordErrorMessage: false, recordErrorStack: false },
  },
  location: { href: "https://web.example/", origin: "https://web.example" },
});

const token = bridge.startSpan(
  "funicular.http.request",
  null,
  {
    "http.request.method": "GET",
    "url.full": "https://web.example/greet?token=private",
    "state.secret": "private",
  },
  "CLIENT",
);
const headers = bridge.inject(token, "/greet");
const crossOriginHeaders = bridge.inject(token, "https://evil.example/greet");
bridge.endSpan(
  token,
  { "http.response.status_code": 200 },
  "error",
  { type: "RuntimeError", message: "private message", stack: "private stack" },
);
await bridge.forceFlush();

const span = exporter.getFinishedSpans()[0];
const result = {
  headers,
  crossOriginHeaders,
  traceId: span.spanContext().traceId,
  spanId: span.spanContext().spanId,
  kind: span.kind,
  attributes: span.attributes,
};
await bridge.shutdown();
process.stdout.write(JSON.stringify(result));
