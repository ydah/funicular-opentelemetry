# frozen_string_literal: true

Funicular::OpenTelemetry.configure do |config|
  config.service_name = ENV.fetch("OTEL_SERVICE_NAME")
  config.service_version = ENV["APP_VERSION"]
  config.environment = Rails.env.to_s

  config.browser do |browser|
    browser.enabled = Rails.env.production?
    if browser.enabled
      browser.otlp_endpoint = "https://otlp-vaxila.mackerelio.com/v1/traces"
      browser.public_headers = {
        "X-Mackerel-Client-Token" => ENV.fetch("MACKEREL_CLIENT_TOKEN")
      }
      browser.sample_ratio = Float(ENV.fetch("OTEL_BROWSER_SAMPLE_RATIO"))
      browser.detail_level = :coarse
      browser.propagate_to = []
    end
  end
end
