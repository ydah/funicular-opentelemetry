# Rails E2E fixture status

The exact Funicular revision in `integration.lock.yml` now provides the
instrumentation, HTTP injection, SSR activation, and JavaScript plugin-asset
contracts required by this fixture. The executable Rails/browser fixture is
the remaining work; this directory currently contains status documentation
only.

The fixture must assert a browser CLIENT span, extracted Rack SERVER span with
the same trace ID, SSR INTERNAL child, DB-like child under the activated SSR
context, privacy exclusions, and cross-origin denial.
