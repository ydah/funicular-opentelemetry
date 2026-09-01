import assert from "node:assert/strict";
import test from "node:test";

import { installLifecycle } from "../src/lifecycle.js";

test("flushes when hidden and removes listeners on stop", () => {
  const listeners = new Map();
  const document = {
    visibilityState: "visible",
    addEventListener: (name, callback) => listeners.set(`d:${name}`, callback),
    removeEventListener: (name) => listeners.delete(`d:${name}`),
  };
  const window = {
    addEventListener: (name, callback) => listeners.set(`w:${name}`, callback),
    removeEventListener: (name) => listeners.delete(`w:${name}`),
    setInterval: () => 1,
    clearInterval: () => {},
  };
  let flushes = 0;
  const bridge = {
    config: { tracing: { maxSpanAgeMs: 1000 } },
    cleanupStale() {},
    forceFlush() {
      flushes += 1;
      return Promise.resolve();
    },
  };
  const stop = installLifecycle(bridge, document, window);
  document.visibilityState = "hidden";
  listeners.get("d:visibilitychange")();
  assert.equal(flushes, 1);
  stop();
  assert.equal(listeners.size, 0);
});
