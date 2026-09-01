# frozen_string_literal: true

require "rails"
require "action_controller/railtie"
require "active_record/railtie"

module FunicularOpenTelemetryExample
  class Application < Rails::Application
    config.root = File.expand_path("..", __dir__)
    config.eager_load = false
    config.secret_key_base = "funicular-opentelemetry-e2e"
    config.hosts.clear
    config.consider_all_requests_local = true
    config.action_controller.allow_forgery_protection = false
  end
end
