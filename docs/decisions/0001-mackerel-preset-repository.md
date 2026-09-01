# ADR 0001: Do not create a Mackerel preset repository

- Status: accepted
- Date: 2026-09-01

## Context

The observability plan allows a `funicular-mackerel` gem only when at least two
provider-specific behaviors require code and automated tests, a real
application has demonstrated duplication or credential risk, and a maintenance
owner exists.

## Decision matrix

| Provider-specific behavior | Docs are enough | Code needed | Automated test needed | Reason |
|---|---:|---:|---:|---|
| Official trace endpoint | Yes | No | No | Generic `otlp_endpoint` accepts the documented HTTPS URL. |
| Client Token header | Yes | No | No | Generic `public_headers` expresses the exact header. |
| Client Token vs API key | Yes | No | No | The explicit ENV/header names and warning avoid presenting a server API key as supported. Generic configuration cannot safely infer credential intent. |
| Regions | Yes | No | No | Mackerel documents no browser region variants. |
| Resource attributes | Yes | No | No | Existing service name, version, and environment fields cover them. |
| Sampling and detail | Yes | No | No | Existing explicit `sample_ratio` and `:coarse` configuration cover them. |
| CSP and CORS | Yes | No | No | These are deployment documentation, not runtime behavior. |
| Provider errors | Yes | No | No | Only HTTP 429 is provider-specific in public docs; generic exporter diagnostics are sufficient. |
| Rails generator | Yes | No | No | It would copy the initializer example and comments without adding behavior. |

No real application evidence or dedicated maintenance owner was supplied.

## Decision

Do not create or scaffold `funicular-mackerel`. Keep the Mackerel integration as
documentation and a sample initializer in `funicular-opentelemetry`.

## Consequences

- There is no provider dependency, exporter, HTTP client, endpoint resolver,
  Rails generator, or release/version matrix to maintain.
- Applications must deliberately configure the official endpoint, Client Token
  header, sampling ratio, and CSP.
- Reconsider only if two or more stable provider behaviors require tested code
  and a real application demonstrates recurring duplication or credential risk.
