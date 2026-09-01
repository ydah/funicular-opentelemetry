module Funicular
  module OpenTelemetry
    BRIDGE_API_VERSION = 1 unless const_defined?(:BRIDGE_API_VERSION)

    class MissingInstrumentationError < StandardError; end unless const_defined?(:MissingInstrumentationError)
    class AlreadyInstalledError < StandardError; end unless const_defined?(:AlreadyInstalledError)

    class << self
      def install_browser!(detail_level: nil, bridge: nil,
                           record_error_message: nil, record_error_stack: nil)
        explicit_bridge = bridge
        bridge ||= Bridge.new
        settings = bridge_settings(bridge)
        detail_level ||= settings["detail_level"] || settings[:detail_level] || :coarse
        record_error_message = !!(settings["record_error_message"] || settings[:record_error_message]) if record_error_message.nil?
        record_error_stack = !!(settings["record_error_stack"] || settings[:record_error_stack]) if record_error_stack.nil?
        installation_settings = [explicit_bridge&.object_id, detail_level.to_sym,
                                 !!record_error_message, !!record_error_stack]
        if @browser_adapter
          unless @browser_installation_settings == installation_settings
            raise AlreadyInstalledError, "OpenTelemetry browser adapter is already installed with a different bridge or options"
          end
          return @browser_adapter
        end
        if (settings["state"] || settings[:state]).to_s == "disabled"
          @browser_bridge = bridge
          @browser_disabled = true
          return false
        end
        unless defined?(Funicular::Instrumentation) &&
            Funicular::Instrumentation.respond_to?(:register) &&
            Funicular::Instrumentation.const_defined?(:SCHEMA_VERSION) &&
            Funicular::Instrumentation::SCHEMA_VERSION == 1
          raise MissingInstrumentationError, "Funicular instrumentation API is unavailable"
        end
        if explicit_bridge.nil? && !bridge_ready(bridge) && !@browser_bridge_warning_emitted
          puts "[Funicular::OpenTelemetry] browser bridge is not ready; tracing is disabled until the plugin asset loads"
          @browser_bridge_warning_emitted = true
        end
        adapter = BrowserAdapter.new(
          detail_level: detail_level,
          bridge: bridge,
          record_error_message: record_error_message,
          record_error_stack: record_error_stack
        )
        Funicular::Instrumentation.register(:opentelemetry, adapter)
        @browser_bridge = bridge
        @browser_disabled = false
        @browser_installation_settings = installation_settings
        @browser_adapter = adapter
      end

      def uninstall_browser!
        installed = !!@browser_adapter
        Funicular::Instrumentation.unregister(:opentelemetry) if installed
        @browser_adapter = nil
        @browser_bridge = nil
        @browser_disabled = false
        @browser_installation_settings = nil
        installed
      end

      unless method_defined?(:diagnostics)
        def diagnostics
          {
            "server_installed" => !!@server_adapter,
            "browser_installed" => !!@browser_adapter,
            "browser_enabled" => !!(@browser_adapter && !@browser_disabled),
            "browser_disabled" => !!@browser_disabled,
            "browser_bridge_ready" => bridge_ready?,
            "instrumentation_available" => instrumentation_available_for_browser?
          }
        end
      end

      private

      def bridge_settings(bridge)
        bridge.respond_to?(:diagnostics) ? (bridge.diagnostics || {}) : {}
      rescue
        {}
      end

      def bridge_ready?
        bridge_ready(@browser_bridge)
      end

      def bridge_ready(bridge)
        !!(bridge && bridge.ready?)
      rescue
        false
      end

      def instrumentation_available_for_browser?
        !!(defined?(Funicular::Instrumentation) &&
          Funicular::Instrumentation.respond_to?(:register) &&
          Funicular::Instrumentation.respond_to?(:unregister) &&
          Funicular::Instrumentation.const_defined?(:SCHEMA_VERSION) &&
          Funicular::Instrumentation::SCHEMA_VERSION == 1)
      end
    end
  end
end
