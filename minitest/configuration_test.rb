# frozen_string_literal: true

require_relative "test_helper"

class ConfigurationTest < Minitest::Test
  def setup
    @config = Funicular::OpenTelemetry::Configuration.new
    @config.service_name = "storefront-web"
    @config.environment = "production"
    @config.browser.enabled = true
    @config.browser.otlp_endpoint = "https://collector.example/v1/traces"
  end

  def test_builds_versioned_public_payload
    payload = @config.browser_payload
    assert_equal 1, payload["schema_version"]
    assert_equal "storefront-web", payload.dig("service", "name")
    assert_equal "coarse", payload.dig("tracing", "detail_level")
    assert_equal false, payload.dig("privacy", "record_error_message")
  end

  def test_requires_service_name
    @config.service_name = nil
    assert_raises(Funicular::OpenTelemetry::ConfigurationError) { @config.browser_payload }
  end

  def test_rejects_unsafe_endpoint_without_echoing_it
    secret = "do-not-echo"
    @config.browser.otlp_endpoint = "https://user:#{secret}@collector.example/v1/traces"
    error = assert_raises(Funicular::OpenTelemetry::ConfigurationError) { @config.browser_payload }
    refute_includes error.message, secret
  end

  def test_allows_http_only_for_local_development
    @config.environment = "development"
    @config.browser.otlp_endpoint = "http://localhost:4318/v1/traces"
    assert @config.browser_payload
    @config.browser.otlp_endpoint = "http://[::1]:4318/v1/traces"
    assert @config.browser_payload

    @config.environment = "production"
    assert_raises(Funicular::OpenTelemetry::ConfigurationError) { @config.browser_payload }
  end

  def test_validates_ratio_bounds
    [-0.1, 1.1].each do |ratio|
      @config.browser.sample_ratio = ratio
      assert_raises(Funicular::OpenTelemetry::ConfigurationError) { @config.browser_payload }
    end
  end

  def test_normalizes_exact_origins_and_rejects_wildcards
    @config.browser.propagate_to = ["https://API.example:443/"]
    assert_equal ["https://api.example"], @config.browser_payload.dig("propagation", "origins")

    @config.browser.propagate_to = ["https://*.example"]
    assert_raises(Funicular::OpenTelemetry::ConfigurationError) { @config.browser_payload }
  end

  def test_rejects_header_newlines_without_echoing_value
    secret = "public-token\r\nInjected: yes"
    @config.browser.public_headers = { "X-Public" => secret }
    error = assert_raises(Funicular::OpenTelemetry::ConfigurationError) { @config.browser_payload }
    refute_includes error.message, secret
    refute_includes @config.browser.inspect, secret
  end

  def test_validates_header_count_and_lengths
    @config.browser.public_headers = 17.times.to_h { |i| ["X-#{i}", "v"] }
    assert_raises(Funicular::OpenTelemetry::ConfigurationError) { @config.browser_payload }

    @config.browser.public_headers = { "X-Public" => "x" * 1_025 }
    assert_raises(Funicular::OpenTelemetry::ConfigurationError) { @config.browser_payload }
  end

  def test_rejects_existing_mode_explicitly
    assert_raises(Funicular::OpenTelemetry::ConfigurationError) do
      @config.browser.mode = :existing
    end
  end
end
