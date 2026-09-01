# frozen_string_literal: true

require_relative "test_helper"
require_relative "../mrblib/funicular_opentelemetry/bridge"

class BridgeTest < Minitest::Test
  Fake = Struct.new(:version) do
    def ready? = true
  end

  def test_accepts_only_bridge_api_v1
    assert Funicular::OpenTelemetry::Bridge.new(Fake.new(1)).ready?
    refute Funicular::OpenTelemetry::Bridge.new(Fake.new(2)).ready?
  end
end
