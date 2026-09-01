# Integration status

Checked: 2026-09-01.

The adapter is pinned to
`ydah/funicular:integration@8d013fcb501b3db038dc10b9077d47f667ccd1bf`.
That commit provides `Funicular::Instrumentation` schema v1, framework hooks,
JavaScript plugin assets, and a vendored PicoRuby runtime from
`0277264982a9262e1f66f6d215aaf85db7a40cef`.

`integration.lock.yml` and `Gemfile.lock` record the same exact commit.
`script/verify_integration_pin`, the Ruby suite, and the JavaScript suite pass
against that dependency.

Current integration evidence:

- `rake test:pico` runs the Browser Adapter through the pinned Funicular
  instrumentation on its vendored PicoRuby runtime.
- `rake test:e2e` executes config meta → generated plugin asset → Pico startup
  order and a local browser CLIENT → W3C extraction → Rack SERVER → real
  Funicular SSR → DB-like child trace.

Remaining: full browser automation against an executable Rails application.
