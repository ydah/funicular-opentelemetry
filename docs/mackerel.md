# Sending Funicular browser traces to Mackerel

Mackerel works with the generic Funicular OpenTelemetry browser configuration.
A separate `funicular-mackerel` gem is intentionally not provided.

```ruby
Funicular::OpenTelemetry.configure do |config|
  config.service_name = "storefront-web"
  config.service_version = ENV["APP_VERSION"]
  config.environment = Rails.env.to_s

  config.browser do |browser|
    browser.enabled = Rails.env.production?
    if browser.enabled
      browser.otlp_endpoint = "https://otlp-vaxila.mackerelio.com/v1/traces"
      browser.public_headers = {
        "X-Mackerel-Client-Token" => ENV.fetch("MACKEREL_CLIENT_TOKEN")
      }
      browser.sample_ratio = Float(ENV.fetch("OTEL_BROWSER_SAMPLE_RATIO"))
      browser.detail_level = :coarse
      browser.propagate_to = []
    end
  end
end
```

Create a Mackerel **Client Token**, not an API key. Client Tokens are scoped to
trace posting but remain visible to every browser user. Never put a
`Mackerel-Api-Key`, server credential, cookie, `Authorization` value, or token
literal in browser configuration or source control.

Choose the sample ratio explicitly from traffic volume and the token's
spans-per-minute limit. Keep `:coarse` until measured debugging needs justify
more spans.

## Browser policy

Add the exporter origin to Content Security Policy:

```text
connect-src 'self' https://otlp-vaxila.mackerelio.com
```

Mackerel's endpoint currently accepts browser preflight requests for
`Content-Type` and `X-Mackerel-Client-Token`. No Rails CORS change is needed for
export itself. Trace-context propagation to a different application origin is
separate: add only exact trusted origins to `browser.propagate_to` and configure
that application to accept `traceparent` and `tracestate`. Do not use wildcards.

## Operations

- Disable export immediately with `browser.enabled = false`.
- Rotate a token by creating a replacement, deploying it, then deleting the old
  token. Deletion takes effect immediately.
- Set and monitor the token's spans-per-minute limit. HTTP 429 means the token
  or organization limit was exceeded; reduce volume or sampling.
- Monitor monthly span usage and cost in Mackerel.
- Keep raw URLs, queries, bodies, state, props, SQL, and error messages out of
  the default trace payload.

See [the verified provider contract](mackerel_provider_contract.md) for sources,
limits, and the verification date.

## Manual smoke test

Use a dedicated test service and the smallest practical sample ratio:

1. Create a temporary Client Token with a low spans-per-minute limit.
2. Set `MACKEREL_CLIENT_TOKEN` outside source control.
3. Load one production-like page and trigger one Funicular operation.
4. Confirm the browser request targets only
   `https://otlp-vaxila.mackerelio.com/v1/traces` and uses
   `X-Mackerel-Client-Token`.
5. Confirm the trace appears under the expected service and contains no raw
   URL, body, state, props, SQL, or credential value.
6. Delete the temporary token and record the adapter SHA, Funicular SHA, date,
   and result without recording the token.

Verification on 2026-09-01: unauthenticated CORS preflight passed. An
authenticated trace was not sent because no dedicated test service or Client
Token was available in this workspace.
