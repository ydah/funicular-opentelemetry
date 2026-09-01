module Funicular
  module OpenTelemetry
    class Bridge
      def initialize(object = nil)
        @object = object
      end

      def ready?
        object = bridge_object
        return false unless object
        version = if object.respond_to?(:version)
          object.version
        else
          object[:version]
        end
        return false unless version.to_i == 1
        !!invoke(object, :ready, :ready?)
      rescue
        false
      end

      def start_span(name, parent_token, attributes, kind)
        invoke(bridge_object, :startSpan, :start_span, name, parent_token, to_js(attributes), kind)
      end

      def end_span(token, attributes, status, error)
        invoke(bridge_object, :endSpan, :end_span, token, to_js(attributes), status, to_js(error))
      end

      def add_event(token, name, attributes)
        invoke(bridge_object, :addEvent, :add_event, token, name, to_js(attributes))
      end

      def inject(token, url)
        result = invoke(bridge_object, :inject, :inject, token, url.to_s)
        return result if result.is_a?(Hash)
        return {} unless defined?(JS) && result
        JSON.parse(JS.global[:JSON].stringify(result).to_s)
      rescue
        {}
      end

      def force_flush
        invoke(bridge_object, :forceFlush, :force_flush)
      rescue
        false
      end

      def shutdown
        invoke(bridge_object, :shutdown, :shutdown)
      rescue
        false
      end

      def diagnostics
        result = invoke(bridge_object, :diagnostics, :diagnostics)
        return result if result.is_a?(Hash)
        return {} unless defined?(JS) && result
        JSON.parse(JS.global[:JSON].stringify(result).to_s)
      rescue
        {}
      end

      private

      def bridge_object
        return @object if @object
        return nil unless defined?(JS)
        JS.global[:__funicular_otel__]
      end

      def invoke(object, js_name, ruby_name, *arguments)
        return nil unless object
        return object.public_send(ruby_name, *arguments) if object.respond_to?(ruby_name)
        object.public_send(js_name, *arguments)
      end

      def to_js(value)
        return value unless defined?(JS::Bridge)
        JS::Bridge.to_js(value)
      end
    end
  end
end
