# Mackerel browser tracing provider contract

Last verified: 2026-09-01 (Asia/Tokyo)

This document records only the contract needed by Funicular's browser
OpenTelemetry adapter. Mackerel's official documentation is authoritative.

## Verified contract

| Item | Verified behavior | Source |
|---|---|---|
| Browser support | Direct trace export from browsers is officially documented. | [Browser setup](https://mackerel.io/ja/docs/entry/tracing/installations/browser) |
| Transport | OTLP/HTTP with protobuf via `@opentelemetry/exporter-trace-otlp-proto`; browser gRPC export is not supported by OpenTelemetry JS. | [Browser setup](https://mackerel.io/ja/docs/entry/tracing/installations/browser), [OpenTelemetry JS exporters](https://opentelemetry.io/docs/languages/js/exporters/#usage-in-the-browser) |
| Trace endpoint | `https://otlp-vaxila.mackerelio.com/v1/traces` | [Browser setup](https://mackerel.io/ja/docs/entry/tracing/installations/browser) |
| Regions | No browser endpoint variants are documented. Do not invent a region setting. | [Browser setup](https://mackerel.io/ja/docs/entry/tracing/installations/browser) |
| Browser credential | A Client Token scoped to trace posting. It is intentionally visible to browser users. | [Client Tokens](https://mackerel.io/docs/entry/tracing/guide/client-token) |
| Authentication header | `X-Mackerel-Client-Token` | [Client Tokens](https://mackerel.io/docs/entry/tracing/guide/client-token) |
| Token format | 64 alphanumeric characters. | [Client Tokens](https://mackerel.io/docs/entry/tracing/guide/client-token) |
| API key distinction | `Mackerel-Api-Key` is a server credential with broader API permissions and must never be placed in browser configuration. | [Client Tokens](https://mackerel.io/docs/entry/tracing/guide/client-token) |
| Creation and revocation | Owners or Managers create Client Tokens from the API Keys tab. Deletion rejects subsequent posts immediately. Rotation is create/deploy/delete because no separate rotation operation is documented. | [Client Tokens](https://mackerel.io/docs/entry/tracing/guide/client-token) |
| CORS | A 2026-09-01 preflight to the trace endpoint returned `Access-Control-Allow-Origin: *`, allowed `POST, OPTIONS`, and allowed `Content-Type, X-Mackerel-Client-Token`. | [Browser setup](https://mackerel.io/ja/docs/entry/tracing/installations/browser) |
| CSP | Applications must include `https://otlp-vaxila.mackerelio.com` in `connect-src`. | [OpenTelemetry JS exporters](https://opentelemetry.io/docs/languages/js/exporters/#configure-csps) |
| Rate limit | A per-token spans/minute limit is configurable; the organization limit also applies. Exceeding either returns HTTP 429. | [Client Tokens](https://mackerel.io/docs/entry/tracing/guide/client-token) |
| Sampling | Mackerel strongly recommends browser sampling and demonstrates `TraceIdRatioBasedSampler(0.1)`. The application must choose an explicit ratio for its traffic and budget. | [Client Tokens](https://mackerel.io/docs/entry/tracing/guide/client-token) |
| Billing | Billing is based on spans posted each month; current allowances and prices must be checked before rollout. | [Tracing pricing](https://mackerel.io/docs/entry/tracing/guide/pricing-mackerel) |
| Request size | Mackerel documents a 6 MB maximum request. Keep the existing bounded batch configuration; do not add a provider-specific exporter. | [Collector setup](https://mackerel.io/docs/entry/tracing/installations/opentelemetry-collector) |
| Resource attributes | `service.name`, `service.version`, and `deployment.environment.name` are used by the official browser example and Mackerel UI. | [Browser setup](https://mackerel.io/ja/docs/entry/tracing/installations/browser) |
| Retention | Traces are retained for 14 days. | [Tracing introduction](https://mackerel.io/docs/entry/tracing/guide/introduction) |

The direct endpoint's preflight was checked with:

```sh
curl -sS -D - -o /dev/null -X OPTIONS \
  https://otlp-vaxila.mackerelio.com/v1/traces \
  -H 'Origin: https://example.com' \
  -H 'Access-Control-Request-Method: POST' \
  -H 'Access-Control-Request-Headers: content-type,x-mackerel-client-token'
```

## Dependency provenance used for the decision

- The local `funicular-opentelemetry` snapshot has no `.git` directory, so an
  OpenTelemetry adapter commit SHA cannot be recorded yet.
- Its `integration.lock.yml` pins Funicular to
  `8d013fcb501b3db038dc10b9077d47f667ccd1bf`.
- That Funicular commit records PicoRuby source revision
  `0277264982a9262e1f66f6d215aaf85db7a40cef` and version `4.0.3`.

The missing adapter repository SHA blocks a release claim; it does not change
the provider contract or the No-Go decision below.

## Remaining unknowns

- Mackerel does not document a separate redirect policy for the trace endpoint.
- The public docs do not provide a complete error-response matrix or a
  browser-specific batch-size recommendation.
- Package names are documented, but exact supported JavaScript versions are
  not pinned by Mackerel.

Use the OpenTelemetry exporter's standard bounded batching and retry behavior.
Do not log response bodies or Client Token values.
