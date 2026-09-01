# frozen_string_literal: true

require_relative "test_helper"
require "opentelemetry/sdk"

class ServerSdkIntegrationTest < Minitest::Test
  def test_ssr_activation_parents_sdk_children_and_is_thread_local
    exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    provider.add_span_processor(
      OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(exporter)
    )
    tracer = provider.tracer(name: "integration-test")
    adapter = Funicular::OpenTelemetry::ServerAdapter.new(
      service_name: "web",
      tracer: tracer
    )

    rack_span = tracer.start_span("rack.request")
    rack_context = OpenTelemetry::Trace.context_with_span(rack_span)
    rack_token = OpenTelemetry::Context.attach(rack_context)
    fixture = SpanFixture.new(
      name: "funicular.ssr.render",
      attributes: { "funicular.ssr.mode" => "route" },
      started_at_us: 1,
      ended_at_us: 2,
      status: :ok,
      error: nil
    )
    state = adapter.start(fixture, nil)

    token = adapter.activate(state)
    begin
      db_span = tracer.start_span("db.query", with_parent: OpenTelemetry::Context.current)
      db_span.finish
      leaked = Thread.new { OpenTelemetry::Context.current.equal?(state[:context]) }.value
      refute leaked
      raise "application error"
    rescue RuntimeError => error
      assert_equal "application error", error.message
    ensure
      adapter.deactivate(token)
    end
    assert_same rack_context, OpenTelemetry::Context.current
    assert adapter.finish(state, fixture)
    OpenTelemetry::Context.detach(rack_token)
    rack_span.finish
    provider.force_flush

    spans = exporter.finished_spans.to_h { |span| [span.name, span] }
    assert_equal spans["rack.request"].hex_trace_id, spans["funicular.ssr.render"].hex_trace_id
    assert_equal spans["rack.request"].hex_span_id, spans["funicular.ssr.render"].hex_parent_span_id
    assert_equal spans["funicular.ssr.render"].hex_span_id, spans["db.query"].hex_parent_span_id
  ensure
    OpenTelemetry::Context.detach(rack_token) if defined?(rack_token) && OpenTelemetry::Context.current.equal?(rack_context)
    provider&.shutdown
  end
end
