import { pathToFileURL } from "node:url";
import { resolve } from "node:path";

const encoded = process.argv[2];
if (!encoded) throw new Error("encoded config is required");

const listeners = new Map();
const meta = { getAttribute: (name) => (name === "content" ? encoded : null) };
globalThis.document = {
  visibilityState: "visible",
  querySelector: (selector) => selector === 'meta[name="funicular-opentelemetry-config"]' ? meta : null,
  addEventListener: (name, handler) => listeners.set(`document:${name}`, handler),
  removeEventListener: (name) => listeners.delete(`document:${name}`),
};
globalThis.location = new URL("http://localhost/");
globalThis.window = globalThis;
globalThis.addEventListener = (name, handler) => listeners.set(`window:${name}`, handler);
globalThis.removeEventListener = (name) => listeners.delete(`window:${name}`);

await import(pathToFileURL(resolve("assets/funicular-opentelemetry.js")).href);

// This is the Pico runtime boundary: the plugin must already have consumed
// the meta tag and published a ready bridge before client Ruby starts.
const runtimeObservedBridgeReady = globalThis.__funicular_otel__?.ready() === true;
const diagnostics = globalThis.__funicular_otel__?.diagnostics() || {};
await globalThis.__funicular_otel__?.shutdown();

process.stdout.write(JSON.stringify({ runtimeObservedBridgeReady, diagnostics }));
