# frozen_string_literal: true

require_relative "test_helper"

class ServerAdapterTest < Minitest::Test
  class FakeSpan
    attr_accessor :status
    attr_reader :attributes, :events, :finished

    def initialize
      @attributes = {}
      @events = []
      @finished = false
    end

    def set_attribute(key, value) = @attributes[key] = value
    def add_event(name, attributes:) = @events << [name, attributes]
    def finish = @finished = true
  end

  class FakeTracer
    attr_reader :starts

    def initialize
      @starts = []
    end

    def start_span(name, **options)
      @starts << [name, options]
      FakeSpan.new
    end
  end

  class FakeContext
    attr_reader :attached, :detached

    def initialize
      @attached = []
      @detached = []
    end

    def current = :rack_context

    def attach(context)
      @attached << context
      :token
    end

    def detach(token) = @detached << token
  end

  module FakeTrace
    class << self
      attr_accessor :current
    end

    def self.context_with_span(span, parent_context:) = [:context, span, parent_context]
    def self.current_span = current
  end

  def setup
    @tracer = FakeTracer.new
    @context = FakeContext.new
    @adapter = Funicular::OpenTelemetry::ServerAdapter.new(
      service_name: "web",
      tracer: @tracer,
      context_api: @context,
      trace_api: FakeTrace
    )
  end

  def fixture(name = "funicular.ssr.render", error: nil)
    SpanFixture.new(
      name: name,
      attributes: { "funicular.ssr.mode" => "route" },
      started_at_us: 1,
      ended_at_us: 2,
      status: error ? :error : :ok,
      error: error
    )
  end

  def test_uses_current_rack_context
    state = @adapter.start(fixture, nil)
    assert_equal :rack_context, @tracer.starts.first.last[:with_parent]
    assert_equal :rack_context, state[:context].last
  end

  def test_uses_explicit_funicular_parent
    @adapter.start(fixture, { context: :funicular_parent })
    assert_equal :funicular_parent, @tracer.starts.first.last[:with_parent]
  end

  def test_activation_uses_official_context_api
    state = @adapter.start(fixture, nil)
    token = @adapter.activate(state)
    @adapter.deactivate(token)
    assert_equal [state[:context]], @context.attached
    assert_equal [:token], @context.detached
  end

  def test_finish_sets_safe_attributes_and_ends
    state = @adapter.start(fixture, nil)
    assert @adapter.finish(state, fixture(error: RuntimeError.new("private")))
    assert_equal "RuntimeError", state[:span].attributes["error.type"]
    refute state[:span].attributes.value?("private")
    assert state[:span].finished
  end

  def test_event_observes_current_ssr_span
    FakeTrace.current = FakeSpan.new
    event = EventFixture.new(name: "funicular.error", attributes: { "error.type" => "RuntimeError" })
    assert @adapter.event(event)
    assert_equal "funicular.error", FakeTrace.current.events.first.first
  ensure
    FakeTrace.current = nil
  end

  def test_component_detail_fine_operation_becomes_parent_event
    parent = @adapter.start(fixture("funicular.component.update"), nil)
    child = @adapter.start(fixture("funicular.component.render"), parent)
    assert_equal :event, child[:mode]
    assert @adapter.finish(child, fixture("funicular.component.render"))
    assert_equal "funicular.component.render", parent[:span].events.first.first
    assert_equal 1, parent[:span].events.first.last["funicular.operation.duration_us"]
  end

  def test_flush_and_shutdown_do_not_touch_host_provider
    assert_nil @adapter.flush
    assert_nil @adapter.shutdown
  end

  def test_official_noop_api_signature
    adapter = Funicular::OpenTelemetry::ServerAdapter.new(service_name: "web")
    state = adapter.start(fixture, nil)
    assert state
    assert adapter.finish(state, fixture)
  end
end
