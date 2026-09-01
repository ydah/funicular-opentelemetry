# frozen_string_literal: true

require_relative "../minitest/test_helper"
require "action_view"
require "open3"

class LoadOrderTest < Minitest::Test
  def setup
    Funicular::OpenTelemetry.reset_configuration!
    Funicular::OpenTelemetry.configure do |config|
      config.service_name = "load-order"
      config.environment = "test"
      config.browser.enabled = true
      config.browser.otlp_endpoint = "http://localhost/v1/traces"
      config.browser.public_headers = { "X-Public-Test" => "public-fixture-value" }
    end
  end

  def test_meta_then_plugin_then_pico_runtime
    view = ActionView::Base.empty
    view.extend(Funicular::OpenTelemetry::Helpers)
    encoded = view.funicular_opentelemetry_config_tag.match(/content="([^"]+)"/)[1]

    stdout, stderr, status = Open3.capture3(
      "node", "test/fixtures/load_order.mjs", encoded,
      chdir: File.expand_path("..", __dir__)
    )
    assert status.success?, stderr
    result = JSON.parse(stdout)
    assert_equal true, result["runtimeObservedBridgeReady"]
    assert_equal "ready", result.dig("diagnostics", "state")
    refute_includes stdout, "public-fixture-value"
  end
end
