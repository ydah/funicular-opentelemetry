# frozen_string_literal: true

require_relative "test_helper"
require_relative "../mrblib/funicular_opentelemetry/bridge"
require_relative "../mrblib/funicular_opentelemetry/filter"
require_relative "../mrblib/funicular_opentelemetry/attribute_mapper"
require_relative "../mrblib/funicular_opentelemetry/browser_adapter"
require_relative "../mrblib/funicular_opentelemetry"

class InstallationTest < Minitest::Test
  class ReadyBridge
    def ready? = true
    def diagnostics = { "detail_level" => "verbose" }
  end

  class DisabledBridge
    def ready? = false
    def diagnostics = { "state" => "disabled", "config_error_code" => "missing_config" }
  end

  class NotReadyBridge
    def ready? = false
    def diagnostics = {}
  end

  def setup
    Funicular.const_set(:Instrumentation, Module.new do
      const_set(:SCHEMA_VERSION, 1)

      class << self
        attr_reader :registered

        def register(name, adapter)
          @registered ||= {}
          raise ArgumentError, "duplicate" if @registered.key?(name)
          @registered[name] = adapter
        end

        def unregister(name)
          @registered&.delete(name)
        end
      end
    end)
  end

  def teardown
    Funicular::OpenTelemetry.uninstall_browser!
    Funicular::OpenTelemetry.uninstall_server!
    Funicular.send(:remove_const, :Instrumentation)
  end

  def test_browser_install_is_explicit_and_idempotent
    bridge = ReadyBridge.new
    adapter = Funicular::OpenTelemetry.install_browser!(bridge: bridge)
    assert_same adapter, Funicular::OpenTelemetry.install_browser!(bridge: bridge)
    assert_same adapter, Funicular::Instrumentation.registered[:opentelemetry]
    assert adapter.enabled?("funicular.vdom.diff")
    assert Funicular::OpenTelemetry.uninstall_browser!
    refute Funicular::OpenTelemetry.uninstall_browser!
  end

  def test_browser_install_rejects_a_different_bridge_or_options
    bridge = ReadyBridge.new
    Funicular::OpenTelemetry.install_browser!(bridge: bridge)

    assert_raises(Funicular::OpenTelemetry::AlreadyInstalledError) do
      Funicular::OpenTelemetry.install_browser!(bridge: ReadyBridge.new)
    end
    error = assert_raises(Funicular::OpenTelemetry::AlreadyInstalledError) do
      Funicular::OpenTelemetry.install_browser!(bridge: bridge, detail_level: :coarse)
    end
    assert_match(/browser adapter is already installed/, error.message)
  end

  def test_disabled_browser_does_not_register
    assert_equal false, Funicular::OpenTelemetry.install_browser!(bridge: DisabledBridge.new)
    assert_nil Funicular::Instrumentation.registered&.[](:opentelemetry)
    assert_equal true, Funicular::OpenTelemetry.diagnostics["browser_disabled"]
  end

  def test_not_ready_browser_registers_a_safe_noop
    adapter = Funicular::OpenTelemetry.install_browser!(bridge: NotReadyBridge.new)
    assert_same adapter, Funicular::Instrumentation.registered[:opentelemetry]
    assert_equal false, Funicular::OpenTelemetry.diagnostics["browser_bridge_ready"]
  end

  def test_missing_default_bridge_warns_once
    output, = capture_io do
      Funicular::OpenTelemetry.install_browser!
      Funicular::OpenTelemetry.install_browser!
    end
    assert_equal 1, output.scan(/browser bridge is not ready/).length
  end

  def test_server_install_respects_disabled_configuration
    Funicular::OpenTelemetry.reset_configuration!
    assert_equal false, Funicular::OpenTelemetry.install_server!
  end

  def test_server_install_is_explicit_and_idempotent
    Funicular::OpenTelemetry.reset_configuration!
    Funicular::OpenTelemetry.configure do |config|
      config.service_name = "web"
      config.server.enabled = true
    end
    adapter = Funicular::OpenTelemetry.install_server!
    assert_same adapter, Funicular::OpenTelemetry.install_server!
    assert_same adapter, Funicular::Instrumentation.registered[:opentelemetry]
  end

  def test_server_install_rejects_changed_configuration
    Funicular::OpenTelemetry.reset_configuration!
    Funicular::OpenTelemetry.configure do |config|
      config.service_name = "web"
      config.server.enabled = true
    end
    Funicular::OpenTelemetry.install_server!
    Funicular::OpenTelemetry.configuration.server.detail_level = :verbose

    error = assert_raises(Funicular::OpenTelemetry::AlreadyInstalledError) do
      Funicular::OpenTelemetry.install_server!
    end
    assert_match(/server adapter is already installed/, error.message)
  end
end
