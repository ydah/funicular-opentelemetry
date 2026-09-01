export function installLifecycle(
  bridge,
  documentObject = globalThis.document,
  windowObject = globalThis.window,
) {
  let timer = null;
  let stopped = false;
  const interval = Math.max(1_000, Math.min(30_000, bridge.config.tracing.maxSpanAgeMs / 2));

  const startTimer = () => {
    if (stopped || timer != null) return;
    timer = windowObject?.setInterval?.(() => bridge.cleanupStale(), interval) ?? null;
  };
  const stopTimer = () => {
    if (timer == null) return;
    windowObject?.clearInterval?.(timer);
    timer = null;
  };
  const visibility = () => {
    if (documentObject?.visibilityState === "hidden") {
      stopTimer();
      void bridge.forceFlush();
    } else {
      startTimer();
    }
  };
  const pagehide = () => {
    stopTimer();
    void bridge.forceFlush();
  };

  documentObject?.addEventListener?.("visibilitychange", visibility);
  windowObject?.addEventListener?.("pagehide", pagehide);
  if (documentObject?.visibilityState !== "hidden") startTimer();

  return () => {
    if (stopped) return;
    stopped = true;
    stopTimer();
    documentObject?.removeEventListener?.("visibilitychange", visibility);
    windowObject?.removeEventListener?.("pagehide", pagehide);
  };
}
