class BrowserAdapterPicoTest < Picotest::Test
  class FakeBridge
    attr_accessor :ready
    attr_reader :calls

    def initialize
      @ready = true
      @calls = []
      @token = 0
    end

    def ready?
      @ready
    end

    def diagnostics
      { "detail_level" => "component" }
    end

    def start_span(name, parent_token, attributes, kind)
      @token += 1
      @calls << ["start", @token, name, parent_token, attributes, kind]
      @token
    end

    def end_span(token, attributes, status, error)
      @calls << ["end", token, attributes, status, error]
      true
    end

    def add_event(token, name, attributes)
      @calls << ["event", token, name, attributes]
      true
    end

    def inject(_token, _url)
      { "traceparent" => "00-0123456789abcdef0123456789abcdef-0123456789abcdef-01",
        "baggage" => "denied" }
    end

    def force_flush
      true
    end

    def shutdown
      true
    end
  end

  def setup
    Funicular::OpenTelemetry.uninstall_browser!
    Funicular::Instrumentation.__reset
    @bridge = FakeBridge.new
  end

  def teardown
    Funicular::OpenTelemetry.uninstall_browser!
    Funicular::Instrumentation.__reset
  end

  def test_real_instrumentation_routes_http_through_the_browser_adapter
    adapter = Funicular::OpenTelemetry.install_browser!(bridge: @bridge)
    assert_equal(true, adapter.enabled?("funicular.http.request"))

    span = Funicular::Instrumentation.start(
      "funicular.http.request", nil,
      { "http.request.method" => "get", "url.full" => "https://private.example/orders" }
    )
    headers = {}
    Funicular::Instrumentation.inject_http_headers(span, headers, "/orders")
    Funicular::Instrumentation.finish(
      span,
      { "http.response.status_code" => 200, "state" => "private" }
    )

    assert_equal("GET", @bridge.calls[0][4]["http.request.method"])
    assert_equal(false, @bridge.calls[0][4].key?("url.full"))
    assert_equal(false, @bridge.calls[-1][2].key?("state"))
    assert_equal(true, headers.key?("traceparent"))
    assert_equal(false, headers.key?("baggage"))
  end

  def test_component_fine_operation_is_an_event_on_its_real_parent
    Funicular::OpenTelemetry.install_browser!(bridge: @bridge)

    Funicular::Instrumentation.instrument("funicular.component.update") do
      Funicular::Instrumentation.instrument("funicular.vdom.diff") { true }
    end

    start = @bridge.calls.find { |call| call[0] == "start" }
    event = @bridge.calls.find { |call| call[0] == "event" }
    assert_equal(start[1], event[1])
    assert_equal("funicular.vdom.diff", event[2])
    assert_equal(true, event[3]["funicular.operation.duration_us"] >= 0)
  end

  def test_not_ready_bridge_is_a_safe_noop
    @bridge.ready = false
    adapter = Funicular::OpenTelemetry.install_browser!(bridge: @bridge)
    assert_equal(false, adapter.enabled?("funicular.boot"))
    assert_equal(nil, Funicular::Instrumentation.start("funicular.boot"))
    assert_equal(false, Funicular::OpenTelemetry.diagnostics["browser_bridge_ready"])
  end
end
