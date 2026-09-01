# frozen_string_literal: true

require "opentelemetry-api"
require_relative "funicular/opentelemetry/version"
require_relative "funicular/opentelemetry/configuration"
require_relative "funicular/opentelemetry/helpers"
require_relative "funicular/opentelemetry/server_adapter"

module Funicular
  module OpenTelemetry
    class MissingInstrumentationError < StandardError; end
    class AlreadyInstalledError < StandardError; end

    class << self
      def configuration
        @configuration ||= Configuration.new
      end

      def configure
        yield configuration
        configuration
      end

      def reset_configuration!
        @configuration = Configuration.new
      end

      def install_server!
        settings = server_installation_settings
        if @server_adapter
          unless @server_installation_settings == settings
            raise AlreadyInstalledError, "OpenTelemetry server adapter is already installed with different configuration"
          end
          return @server_adapter
        end
        return false unless settings[0]
        ensure_instrumentation!
        configuration.validate_common!
        adapter = ServerAdapter.new(
          service_name: configuration.service_name,
          service_version: configuration.service_version,
          detail_level: configuration.server.detail_level
        )
        Funicular::Instrumentation.register(:opentelemetry, adapter)
        @server_installation_settings = settings
        @server_adapter = adapter
      end

      def uninstall_server!
        return false unless @server_adapter
        Funicular::Instrumentation.unregister(:opentelemetry)
        @server_adapter = nil
        @server_installation_settings = nil
        true
      end

      def diagnostics
        bridge_ready = begin
          !!(@browser_bridge && @browser_bridge.ready?)
        rescue StandardError
          false
        end
        {
          "server_installed" => !!@server_adapter,
          "browser_installed" => !!@browser_adapter,
          "browser_enabled" => if @browser_adapter || @browser_disabled
            !!(@browser_adapter && !@browser_disabled)
          else
            !!configuration.browser.enabled
          end,
          "browser_disabled" => !!@browser_disabled,
          "browser_bridge_ready" => bridge_ready,
          "instrumentation_available" => instrumentation_available?
        }
      end

      private

      def server_installation_settings
        [
          !!configuration.server.enabled,
          configuration.service_name&.to_s&.dup,
          configuration.service_version&.to_s&.dup,
          configuration.server.detail_level.to_sym
        ]
      end

      def instrumentation_available?
        defined?(Funicular::Instrumentation) &&
          Funicular::Instrumentation.respond_to?(:register) &&
          Funicular::Instrumentation.respond_to?(:unregister) &&
          Funicular::Instrumentation.const_defined?(:SCHEMA_VERSION) &&
          Funicular::Instrumentation::SCHEMA_VERSION == 1
      end

      def ensure_instrumentation!
        return if instrumentation_available?
        raise MissingInstrumentationError, "Funicular instrumentation API is unavailable"
      end
    end
  end
end

require_relative "funicular/opentelemetry/railtie" if defined?(Rails::Railtie)
