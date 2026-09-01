import { trace } from "@opentelemetry/api";
import { W3CTraceContextPropagator } from "@opentelemetry/core";
import { OTLPTraceExporter } from "@opentelemetry/exporter-trace-otlp-proto";
import { resourceFromAttributes } from "@opentelemetry/resources";
import {
  BatchSpanProcessor,
  ParentBasedSampler,
  TraceIdRatioBasedSampler,
} from "@opentelemetry/sdk-trace-base";
import { WebTracerProvider } from "@opentelemetry/sdk-trace-web";

export function createProvider(config, overrides = {}) {
  const Exporter = overrides.OTLPTraceExporter || OTLPTraceExporter;
  const Processor = overrides.BatchSpanProcessor || BatchSpanProcessor;
  const Provider = overrides.WebTracerProvider || WebTracerProvider;
  const apiTrace = overrides.trace || trace;
  const propagator = overrides.propagator || new W3CTraceContextPropagator();
  const rawExporter = new Exporter({
    url: config.exporter.endpoint,
    headers: config.exporter.headers,
    timeoutMillis: config.exporter.timeoutMs,
  });
  const exportCounters = { success: 0, failure: 0 };
  const exporter = safeExporter(rawExporter, exportCounters);
  const processor = new Processor(exporter, {
    maxQueueSize: 512,
    maxExportBatchSize: 64,
    scheduledDelayMillis: 5_000,
    exportTimeoutMillis: config.exporter.timeoutMs,
    disableAutoFlushOnDocumentHide: true,
  });
  const provider = new Provider({
    resource: resourceFromAttributes({
      "service.name": config.service.name,
      ...(config.service.version ? { "service.version": config.service.version } : {}),
      ...(config.service.environment
        ? { "deployment.environment.name": config.service.environment }
        : {}),
    }),
    sampler: new ParentBasedSampler({
      root: new TraceIdRatioBasedSampler(config.tracing.sampleRatio),
    }),
    spanProcessors: [processor],
  });

  if (!apiTrace.setGlobalTracerProvider(provider)) {
    void Promise.resolve(provider.shutdown()).catch(() => {});
    throw new Error("global_provider_conflict");
  }
  return {
    provider,
    tracer: provider.getTracer("funicular-opentelemetry", "0.1.0"),
    propagator,
    exportCounters,
  };
}

function safeExporter(delegate, counters) {
  return {
    delegate,
    export(spans, callback) {
      try {
        delegate.export(spans, (result) => {
          if (result?.code === 0) counters.success += spans.length;
          else counters.failure += spans.length;
          callback(result);
        });
      } catch {
        counters.failure += spans.length;
        callback({ code: 1, error: new Error("export_failed") });
      }
    },
    forceFlush: () => delegate.forceFlush?.() || Promise.resolve(),
    shutdown: () => delegate.shutdown(),
  };
}
