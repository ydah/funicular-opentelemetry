# frozen_string_literal: true

require_relative "test_helper"
require "action_view"

class HelpersTest < Minitest::Test
  class View
    include Funicular::OpenTelemetry::Helpers
  end

  def setup
    Funicular::OpenTelemetry.reset_configuration!
  end

  def test_disabled_returns_empty_output
    assert_equal "", View.new.funicular_opentelemetry_config_tag
  end

  def test_outputs_decodable_base64url_json_meta
    Funicular::OpenTelemetry.configure do |config|
      config.service_name = "web<&>"
      config.environment = "production"
      config.browser.enabled = true
      config.browser.otlp_endpoint = "https://collector.example/v1/traces"
    end
    html = View.new.funicular_opentelemetry_config_tag
    encoded = html.match(/content="([^"]+)"/)[1]
    payload = JSON.parse(Base64.urlsafe_decode64(encoded))
    assert_equal 1, payload["schema_version"]
    assert_equal "web<&>", payload.dig("service", "name")
    refute_includes html, "<script"
    refute_includes html, "web<&>"
  end

  def test_enforces_encoded_payload_limit
    Funicular::OpenTelemetry.configure do |config|
      config.service_name = "web"
      config.environment = "production"
      config.browser.enabled = true
      config.browser.otlp_endpoint = "https://collector.example/v1/traces"
      config.browser.public_headers = 8.times.to_h { |i| ["X-Public-#{i}", "x" * 1_024] }
    end
    assert_raises(Funicular::OpenTelemetry::ConfigurationError) do
      View.new.funicular_opentelemetry_config_tag
    end
  end

  def test_uses_action_view_safe_tag_builder
    Funicular::OpenTelemetry.configure do |config|
      config.service_name = "web"
      config.environment = "production"
      config.browser.enabled = true
      config.browser.otlp_endpoint = "https://collector.example/v1/traces"
    end
    view = ActionView::Base.empty
    view.extend(Funicular::OpenTelemetry::Helpers)
    html = view.funicular_opentelemetry_config_tag
    assert html.html_safe?
    assert_match(/\A<meta name="funicular-opentelemetry-config" content="[A-Za-z0-9_-]+">\z/, html)
  end
end
