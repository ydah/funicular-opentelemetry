# frozen_string_literal: true

require_relative "../minitest/test_helper"
require "open3"
require "opentelemetry/sdk"
require "opentelemetry/instrumentation/active_record"
require "rack/mock"
require_relative "../examples/rails_app/config/application"
require_relative "../examples/rails_app/app/controllers/traces_controller"
require_relative "../examples/rails_app/lib/trace_context_middleware"

class DistributedTraceTest < Minitest::Test
  APP_DIR = File.expand_path("../examples/rails_app/app/funicular", __dir__)

  FunicularOpenTelemetryExample::Application.initialize!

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
    previous_provider = OpenTelemetry.tracer_provider
    OpenTelemetry.tracer_provider = provider
    OpenTelemetry::Instrumentation::ActiveRecord::Instrumentation.instance.install
    ActiveRecord::Base.establish_connection(
      ENV["DATABASE_URL"] || { adapter: "postgresql", database: "postgres" }
    )
    ActiveRecord::Base.connection.execute(
      "CREATE TEMPORARY TABLE example_trace_records (id bigint PRIMARY KEY)"
    )
    tracer = provider.tracer(name: "server-e2e")
    Funicular::SSR::Runtime.reset_app!
    Funicular::SSR::Runtime.boot!(APP_DIR)
    Funicular::Instrumentation.__reset
    Funicular::Instrumentation.register(
      :opentelemetry,
      Funicular::OpenTelemetry::ServerAdapter.new(service_name: "server-e2e", tracer: tracer)
    )
    TracesController.tracer = tracer
    app = FunicularOpenTelemetryExample::TraceContextMiddleware.new(
      FunicularOpenTelemetryExample::Application,
      tracer: tracer
    )
    response = Rack::MockRequest.new(app).get(
      "/greet",
      "HTTP_TRACEPARENT" => browser.dig("headers", "traceparent"),
      "HTTP_TRACESTATE" => browser.dig("headers", "tracestate")
    )
    assert_equal 200, response.status
    assert_includes response.body, "Rails endpoint"
    provider.force_flush

    spans = exporter.finished_spans.to_h { |span| [span.name, span] }
    rack = spans.fetch("rack.request")
    controller = spans.fetch("rails.controller.action")
    ssr = spans.fetch("funicular.ssr.render")
    db = spans.fetch("ExampleTraceRecord query")
    assert_equal OpenTelemetry::Trace::SpanKind::SERVER, rack.kind
    assert_equal OpenTelemetry::Trace::SpanKind::INTERNAL, controller.kind
    assert_equal OpenTelemetry::Trace::SpanKind::INTERNAL, ssr.kind
    assert_equal OpenTelemetry::Trace::SpanKind::INTERNAL, db.kind
    assert_equal "OpenTelemetry::Instrumentation::ActiveRecord", db.instrumentation_scope.name
    assert_equal browser.fetch("traceId"), rack.hex_trace_id
    assert_equal browser.fetch("spanId"), rack.hex_parent_span_id
    assert_equal rack.hex_span_id, controller.hex_parent_span_id
    assert_equal controller.hex_span_id, ssr.hex_parent_span_id
    assert_equal ssr.hex_span_id, db.hex_parent_span_id
    assert_equal "route", ssr.attributes["funicular.ssr.mode"]
    assert_equal true, ssr.attributes["funicular.route.matched"]
    refute ssr.attributes.keys.any? { |key| key.match?(/state|props|url|query|body|sql|user/) }
    refute db.attributes.keys.any? { |key| key.match?(/statement|query|sql/) }
  ensure
    TracesController.tracer = nil if defined?(TracesController)
    Funicular::Instrumentation.__reset if defined?(Funicular::Instrumentation)
    ActiveRecord::Base.connection_pool.disconnect! if defined?(ActiveRecord::Base) && ActiveRecord::Base.connected?
    OpenTelemetry.tracer_provider = previous_provider if previous_provider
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

end
