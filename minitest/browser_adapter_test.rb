# frozen_string_literal: true

require_relative "test_helper"
require_relative "../mrblib/funicular_opentelemetry/bridge"
require_relative "../mrblib/funicular_opentelemetry/filter"
require_relative "../mrblib/funicular_opentelemetry/attribute_mapper"
require_relative "../mrblib/funicular_opentelemetry/browser_adapter"

class BrowserAdapterTest < Minitest::Test
  class FakeBridge
    attr_accessor :ready
    attr_reader :calls

    def initialize
      @ready = true
      @calls = []
      @next_token = 10
    end

    def ready? = @ready

    def start_span(*args)
      @calls << [:start, *args]
      @next_token += 1
    end

    def end_span(*args)
      @calls << [:end, *args]
      true
    end

    def add_event(*args)
      @calls << [:event, *args]
      true
    end

    def inject(*) = { "traceparent" => "00-a-b-01", "baggage" => "denied" }
    def force_flush = @calls << [:flush]
    def shutdown = @calls << [:shutdown]
  end

  def setup
    @bridge = FakeBridge.new
    @adapter = Funicular::OpenTelemetry::BrowserAdapter.new(
      detail_level: :component,
      bridge: @bridge
    )
  end

  def span(name, attributes = {}, error: nil, id: nil)
    SpanFixture.new(
      name: name,
      attributes: attributes,
      started_at_us: 100,
      ended_at_us: 250,
      status: error ? :error : :ok,
      error: error,
      id: id
    )
  end

  def test_passes_explicit_parent_token
    state = @adapter.start(span("funicular.component.update"), { token: 7 })
    assert_equal :span, state[:mode]
    assert_equal 7, @bridge.calls.first[2]
  end

  def test_component_fine_operation_becomes_parent_event
    state = @adapter.start(span("funicular.vdom.diff"), { token: 7 })
    assert_equal :event, state[:mode]
    @adapter.finish(state, span("funicular.vdom.diff"))
    call = @bridge.calls.last
    assert_equal :event, call[0]
    assert_equal 7, call[1]
    assert_equal 150, call[3]["funicular.operation.duration_us"]
  end

  def test_fine_operation_without_parent_falls_back_to_span
    state = @adapter.start(span("funicular.vdom.diff"), nil)
    assert_equal :span, state[:mode]
  end

  def test_unknown_custom_span_is_dropped
    refute @adapter.enabled?("custom.secret")
    assert_nil @adapter.start(span("custom.secret"), nil)
  end

  def test_bridge_absence_is_noop
    @bridge.ready = false
    refute @adapter.enabled?("funicular.boot")
    assert_nil @adapter.start(span("funicular.boot"), nil)
  end

  def test_error_is_redacted_by_default
    error = RuntimeError.new("private message")
    state = @adapter.start(span("funicular.http.request"), nil)
    @adapter.finish(state, span("funicular.http.request", {}, error: error))
    metadata = @bridge.calls.last.last
    assert_equal "RuntimeError", metadata["type"]
    refute metadata.key?("message")
    refute metadata.key?("stack")
  end

  def test_standalone_event_uses_active_parent_token
    parent_span = span("funicular.component.update", {}, id: 42)
    state = @adapter.start(parent_span, nil)
    event = EventFixture.new(
      name: "funicular.error",
      attributes: { "error.type" => "RuntimeError" },
      parent_id: 42
    )
    assert @adapter.event(event)
    assert_equal [:event, state[:token], "funicular.error"], @bridge.calls.last.first(3)
    @adapter.finish(state, parent_span)
  end

  def test_parent_token_index_is_bounded
    (Funicular::OpenTelemetry::BrowserAdapter::MAX_TRACKED_SPANS + 1).times do |id|
      @adapter.start(span("funicular.component.update", {}, id: id + 1), nil)
    end
    tracked = @adapter.instance_variable_get(:@tokens_by_span_id)
    assert_equal Funicular::OpenTelemetry::BrowserAdapter::MAX_TRACKED_SPANS, tracked.length
  end

  def test_injection_is_allowlisted_and_existing_header_wins
    headers = { "TraceParent" => "existing" }
    @adapter.inject_http_headers({ token: 1 }, headers, "/orders")
    assert_equal "existing", headers["TraceParent"]
    refute headers.key?("baggage")
  end

  def test_flush_and_shutdown_are_best_effort
    assert_nil @adapter.flush
    assert_nil @adapter.shutdown
    assert_includes @bridge.calls, [:flush]
    assert_includes @bridge.calls, [:shutdown]
  end
end
