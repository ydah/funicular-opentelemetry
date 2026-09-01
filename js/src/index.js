import { FunicularOtelBridge, publicBridge } from "./bridge.js";
import {
  ConfigurationError,
  readConfiguration,
  validateConfiguration,
} from "./configuration.js";
import { installLifecycle } from "./lifecycle.js";
import { createProvider } from "./provider.js";

function boot() {
  if (globalThis.__funicular_otel__) return;
  try {
    const config = validateConfiguration(readConfiguration());
    const sdk = createProvider(config);
    const bridge = new FunicularOtelBridge({ ...sdk, config });
    bridge.stopLifecycle = installLifecycle(bridge);
    globalThis.__funicular_otel__ = publicBridge(bridge);
  } catch (error) {
    const code = error instanceof ConfigurationError
      ? error.code
      : error?.message === "global_provider_conflict"
        ? "global_provider_conflict"
        : "startup_failed";
    globalThis.__funicular_otel__ = disabledBridge(code);
    globalThis.console?.warn?.("Funicular OpenTelemetry disabled due to invalid or conflicting configuration");
  }
}

function disabledBridge(code) {
  const diagnostics = Object.freeze({
    ready: false,
    state: "disabled",
    provider_mode: "standalone",
    active_span_count: 0,
    config_error_code: code.slice(0, 64),
  });
  return Object.freeze({
    version: 1,
    ready: () => false,
    startSpan: () => null,
    endSpan: () => false,
    addEvent: () => false,
    inject: () => ({}),
    forceFlush: () => Promise.resolve(false),
    shutdown: () => Promise.resolve(true),
    diagnostics: () => diagnostics,
  });
}

boot();
