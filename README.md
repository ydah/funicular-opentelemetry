# funicular-opentelemetry

OpenTelemetry adapter for Funicular browser and SSR instrumentation. It keeps
Funicular vendor-neutral: this gem owns the browser bridge, OTLP exporter,
W3C Trace Context propagation, and the CRuby adapter.

> Development status: the required Funicular instrumentation and plugin-asset
> contract is available through the exact revision in `integration.lock.yml`.
> Ruby, JavaScript, vendored PicoRuby, plugin load-order, and local distributed
> trace tests run against that pin. Full Rails/browser automation remains to be
> added.

## Install

```ruby
gem "funicular-opentelemetry", group: :funicular
```

Configure the public browser payload in a Rails initializer:

```ruby
Funicular::OpenTelemetry.configure do |config|
  config.service_name = "storefront-web"
  config.service_version = ENV["APP_VERSION"]
  config.environment = Rails.env.to_s

  config.browser do |browser|
    browser.enabled = Rails.env.production?
    browser.otlp_endpoint = ENV["OTEL_BROWSER_TRACES_ENDPOINT"]
    browser.public_headers = {
      "X-Public-Client-Token" => ENV["OTEL_BROWSER_PUBLIC_TOKEN"]
    }
    browser.sample_ratio = 0.1
    browser.detail_level = :coarse
  end

  config.server do |server|
    server.enabled = true
    server.detail_level = :component
  end
end
```

The values in `public_headers` are visible to every browser user. Never put an
API key, admin credential, cookie, or `Authorization` value there.

Load the config and plugin asset before PicoRuby:

```erb
<%= funicular_opentelemetry_config_tag %>
<%= funicular_plugin_include_tags %>
<%= picoruby_include_tag defer: true %>
```

Then explicitly install each runtime adapter:

```ruby
# PicoRuby browser entrypoint
Funicular::OpenTelemetry.install_browser!

# Rails initializer, after the host configures OpenTelemetry SDK/exporters
Funicular::OpenTelemetry.install_server!
```

Repeating an install with the same effective configuration is safe. Changing
the server configuration, browser bridge, or browser options requires calling
the matching `uninstall_*!` first; otherwise `AlreadyInstalledError` is raised.
A disabled browser bridge is not registered. A missing/not-ready bridge is a
safe no-op and is reported by `Funicular::OpenTelemetry.diagnostics`.

The server adapter only uses `opentelemetry-api`; the host application owns
the SDK, Rack/Rails instrumentation, exporter, flush, and shutdown.

## Detail levels

- `coarse`: boot, navigation, HTTP, hydration/error events
- `component`: coarse plus component mount/hydrate/update; fine operations are
  duration events on the component span
- `verbose`: all built-in Funicular spans

Unknown custom spans are dropped. Raw URLs, queries, bodies, state, props, SQL,
user identifiers, error messages, and stacks are not exported by default.

## HTTP propagation

Relative and same-origin HTTP(S) URLs are allowed by default. Cross-origin
propagation requires an exact origin in `browser.propagate_to`; wildcards and
suffix matching are rejected. Existing `traceparent`/`tracestate` headers win.
Cross-origin use may require CORS to allow those headers.

## Browser operations

The committed asset is built with:

```sh
npm ci
npm run build
```

Your CSP must permit the OTLP origin in `connect-src`. Export is batched and
bounded; page lifecycle flushes are best effort and never use synchronous XHR.
Turbo navigation needs no special hook: Funicular navigation spans continue in
the same page, while `visibilitychange` and `pagehide` trigger best-effort flush.

For troubleshooting, inspect only the safe counters and policy state exposed by
`window.__funicular_otel__.diagnostics()` in the browser or
`Funicular::OpenTelemetry.diagnostics` on CRuby. Neither surface returns the
endpoint, public headers, attributes, URLs, or error text.

## Attribute mapping

| Funicular input | OpenTelemetry output |
|---|---|
| `funicular.boot.result` | `funicular.boot.result` |
| `funicular.local_database.enabled` | `funicular.local_database.enabled` |
| `funicular.durability` | `funicular.durability` |
| `funicular.component.class` | `funicular.component.class` |
| `funicular.component.child_count` | `funicular.component.child_count` |
| `funicular.update.reason` | `funicular.update.reason` |
| `funicular.update.changed_key_count` | `funicular.update.changed_key_count` |
| `funicular.diff.empty` | `funicular.diff.empty` |
| `funicular.patch.count` | `funicular.patch.count` |
| `funicular.root.replaced` | `funicular.root.replaced` |
| `funicular.events.phase` | `funicular.events.phase` |
| `funicular.event_listener.count` | `funicular.event_listener.count` |
| `funicular.hydration.result` | `funicular.hydration.result` |
| `funicular.navigation.kind` | `funicular.navigation.kind` |
| `funicular.route.matched` | `funicular.route.matched` |
| `funicular.route.pattern` | `funicular.route.pattern` |
| `funicular.http.result` | `funicular.http.result` |
| `funicular.error.source` | `funicular.error.source` |
| `funicular.ssr.mode` | `funicular.ssr.mode` |
| `http.request.method` | `http.request.method` |
| `http.response.status_code` | `http.response.status_code` |
| `error.type` | `error.type` |
| duration of fine component operation | `funicular.operation.duration_us` event attribute |

## Mackerel

See [docs/mackerel.md](docs/mackerel.md). A dedicated provider gem is not
needed: the generic endpoint and public-header configuration covers it.

## Development dependency

`integration.lock.yml` records an exact commit from `ydah/funicular`'s
`integration` branch. `script/verify_integration_pin` checks that the Bundler
lock matches and that the pinned commit provides instrumentation schema v1.
