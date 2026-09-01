# Rails E2E fixture

This is an executable minimal Rails application used by `rake test:e2e`. A
Node OpenTelemetry CLIENT span supplies `traceparent` to `Rack::MockRequest`;
the host-owned middleware extracts it with the official W3C propagator before
the request enters the real Rails route and controller.

The test asserts this chain:

```text
browser CLIENT → Rack SERVER → Rails controller → Funicular SSR → Active Record → PostgreSQL
```

It also checks privacy exclusions and cross-origin propagation denial without
starting a network server, browser driver, collector, or external backend. The
database step uses the official Active Record instrumentation and executes a
read-only query against PostgreSQL.

```sh
bundle exec rake test:e2e
```
