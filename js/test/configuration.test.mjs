import assert from "node:assert/strict";
import test from "node:test";

import {
  ConfigurationError,
  readConfiguration,
  validateConfiguration,
} from "../src/configuration.js";

function validConfig() {
  return {
    schema_version: 1,
    enabled: true,
    mode: "standalone",
    service: { name: "web", version: "1", environment: "production" },
    exporter: {
      endpoint: "https://collector.example/v1/traces",
      public_headers: { "X-Public": "token" },
      timeout_ms: 5000,
    },
    tracing: {
      sample_ratio: 0.1,
      detail_level: "coarse",
      max_active_spans: 16,
      max_span_age_ms: 1000,
    },
    propagation: { same_origin: true, origins: ["https://api.example:443"] },
    privacy: { record_error_message: false, record_error_stack: false, baggage: false },
  };
}

test("reads Base64URL JSON without executing JavaScript", () => {
  const encoded = Buffer.from(JSON.stringify(validConfig())).toString("base64url");
  const document = {
    querySelector: () => ({ getAttribute: () => encoded }),
  };
  assert.equal(readConfiguration(document).schema_version, 1);
});
test("normalizes exact origins", () => {
  const config = validateConfiguration(validConfig(), {
    origin: "https://web.example",
  });
  assert.deepEqual(config.propagation.origins, ["https://api.example"]);
});

test("rejects endpoint userinfo without exposing values", () => {
  const config = validConfig();
  const secret = "do-not-echo";
  config.exporter.endpoint = `https://user:${secret}@collector.example/v1/traces`;
  assert.throws(
    () => validateConfiguration(config),
    (error) => error instanceof ConfigurationError && !error.message.includes(secret),
  );
});

test("allows localhost HTTP only in development", () => {
  const config = validConfig();
  config.service.environment = "development";
  config.exporter.endpoint = "http://localhost:4318/v1/traces";
  assert.ok(validateConfiguration(config));
  config.service.environment = "production";
  assert.throws(() => validateConfiguration(config), { code: "endpoint_requires_https" });
});

test("rejects wildcard origins and header newlines", () => {
  const wildcard = validConfig();
  wildcard.propagation.origins = ["https://*.example"];
  assert.throws(() => validateConfiguration(wildcard), { code: "origin_wildcard" });

  const header = validConfig();
  header.exporter.public_headers = { "X-Public": "token\r\nInjected: yes" };
  assert.throws(() => validateConfiguration(header), { code: "invalid_public_header" });
});

test("rejects prototype pollution objects", () => {
  const config = validConfig();
  config.exporter.public_headers = JSON.parse('{"__proto__":"bad"}');
  assert.throws(() => validateConfiguration(config), { code: "invalid_public_header" });
  assert.equal({}.bad, undefined);
});

test("rejects unsupported existing mode explicitly", () => {
  const config = validConfig();
  config.mode = "existing";
  assert.throws(() => validateConfiguration(config), { code: "unsupported_mode" });
});
