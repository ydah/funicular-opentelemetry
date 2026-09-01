# frozen_string_literal: true

require_relative "../minitest/test_helper"
require "bundler"
require "open3"
require "opentelemetry/sdk"
require "funicular/ssr"

class DistributedTraceTest < Minitest::Test
  FUNICULAR_ROOT = Gem.loaded_specs.fetch("funicular").full_gem_path
  APP_DIR = File.join(FUNICULAR_ROOT, "minitest", "fixtures", "funicular_app")

  def test_browser_client_to_rack_ssr_and_db_child
    browser = browser_client
    assert_equal 2, browser.fetch("kind") # OpenTelemetry JS SpanKind.CLIENT
    assert_empty browser.fetch("crossOriginHeaders")
    refute browser.fetch("attributes").key?("url.full")
    refute browser.fetch("attributes").key?("state.secret")
    refute browser.fetch("attributes").key?("exception.message")
    refute browser.fetch("attributes").key?("exception.stacktrace")

    exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(exporter))
    tracer = provider.tracer(name: "server-e2e")
    extracted = OpenTelemetry::Trace::Propagation::TraceContext::TextMapPropagator.new.extract(
      browser.fetch("headers")
    )
    rack_span = tracer.start_span(
      "rack.request",
      with_parent: extracted,
      kind: OpenTelemetry::Trace::SpanKind::SERVER,
      attributes: { "http.request.method" => "GET", "http.route" => "/greet" }
    )
    rack_context = OpenTelemetry::Trace.context_with_span(rack_span, parent_context: extracted)

    Funicular::SSR::Runtime.reset_app!
    Funicular::SSR::Runtime.boot!(APP_DIR)
    install_db_probe(tracer)
    Funicular::Instrumentation.__reset
    Funicular::Instrumentation.register(
      :opentelemetry,
      Funicular::OpenTelemetry::ServerAdapter.new(service_name: "server-e2e", tracer: tracer)
    )

    rack_token = OpenTelemetry::Context.attach(rack_context)
    result = Funicular::SSR.render(
      path: "/greet",
      state: { title: "Private state stays out of spans" },
      source_dir: APP_DIR
    )
    assert_includes result[:html], "Private state stays out of spans"
    OpenTelemetry::Context.detach(rack_token)
    rack_token = nil
    rack_span.finish
    rack_span = nil
    provider.force_flush

    spans = exporter.finished_spans.to_h { |span| [span.name, span] }
    rack = spans.fetch("rack.request")
    ssr = spans.fetch("funicular.ssr.render")
    db = spans.fetch("db.query")
    assert_equal OpenTelemetry::Trace::SpanKind::SERVER, rack.kind
    assert_equal OpenTelemetry::Trace::SpanKind::INTERNAL, ssr.kind
    assert_equal OpenTelemetry::Trace::SpanKind::CLIENT, db.kind
    assert_equal browser.fetch("traceId"), rack.hex_trace_id
    assert_equal browser.fetch("spanId"), rack.hex_parent_span_id
    assert_equal rack.hex_span_id, ssr.hex_parent_span_id
    assert_equal ssr.hex_span_id, db.hex_parent_span_id
    assert_equal "route", ssr.attributes["funicular.ssr.mode"]
    assert_equal true, ssr.attributes["funicular.route.matched"]
    refute ssr.attributes.keys.any? { |key| key.match?(/state|props|url|query|body|sql|user/) }
  ensure
    OpenTelemetry::Context.detach(rack_token) if defined?(rack_token) && rack_token
    rack_span&.finish
    Funicular::Instrumentation.__reset if defined?(Funicular::Instrumentation)
    provider&.shutdown
  end

  private

  def browser_client
    stdout, stderr, status = Open3.capture3(
      "node", "test/fixtures/browser_client_e2e.mjs",
      chdir: File.expand_path("..", __dir__)
    )
    assert status.success?, stderr
    JSON.parse(stdout)
  end

  def install_db_probe(tracer)
    return if GreetingComponent.ancestors.any? { |ancestor| ancestor.name == "DistributedTraceDbProbe" }

    probe = Module.new do
      define_method(:render) do
        span = tracer.start_span(
          "db.query",
          with_parent: OpenTelemetry::Context.current,
          kind: OpenTelemetry::Trace::SpanKind::CLIENT,
          attributes: { "db.system.name" => "fixture" }
        )
        span.finish
        super()
      end
    end
    Object.const_set(:DistributedTraceDbProbe, probe)
    GreetingComponent.prepend(probe)
  end
end
