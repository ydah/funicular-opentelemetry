# frozen_string_literal: true

require_relative "../../../mrblib/funicular_opentelemetry/filter"
require_relative "../../../mrblib/funicular_opentelemetry/attribute_mapper"

module Funicular
  module OpenTelemetry
    class ServerAdapter
      INSTRUMENTATION_NAME = "funicular-opentelemetry"

      def initialize(service_name:, service_version: nil, detail_level: :component,
                     tracer: nil, context_api: ::OpenTelemetry::Context,
                     trace_api: ::OpenTelemetry::Trace)
        @filter = Filter.new(detail_level, server: true)
        @mapper = AttributeMapper.new
        @context_api = context_api
        @trace_api = trace_api
        @tracer = tracer || ::OpenTelemetry.tracer_provider.tracer(
          name: INSTRUMENTATION_NAME,
          version: service_version,
          attributes: { "service.name" => service_name.to_s }
        )
      end

      def enabled?(name)
        @filter.enabled?(name)
      end

      def start(span, parent_state)
        action = @filter.action(span.name)
        return nil if action == :drop
        if action == :event && parent_state && parent_state[:span]
          return {
            mode: :event,
            span: parent_state[:span],
            context: parent_state[:context],
            started_at_us: span.started_at_us
          }
        end
        parent_context = parent_state && parent_state[:context]
        parent_context ||= @context_api.current
        otel_span = @tracer.start_span(
          span.name.to_s,
          with_parent: parent_context,
          attributes: @mapper.map(span.attributes),
          kind: span_kind(span.name)
        )
        {
          mode: :span,
          span: otel_span,
          context: @trace_api.context_with_span(otel_span, parent_context: parent_context)
        }
      rescue StandardError
        nil
      end

      def finish(state, span)
        return false unless state && state[:span]
        otel_span = state[:span]
        if state[:mode] == :event
          attributes = @mapper.map(span.attributes, span.error)
          duration = span.ended_at_us.to_i - state[:started_at_us].to_i
          attributes["funicular.operation.duration_us"] = duration < 0 ? 0 : duration
          otel_span.add_event(span.name.to_s, attributes: attributes)
          return true
        end
        @mapper.map(span.attributes, span.error).each { |key, value| otel_span.set_attribute(key, value) }
        otel_span.status = if span.error
          ::OpenTelemetry::Trace::Status.error
        else
          ::OpenTelemetry::Trace::Status.ok
        end
        otel_span.finish
        true
      rescue StandardError
        false
      end

      def activate(state)
        return nil unless state && state[:context]
        @context_api.attach(state[:context])
      end

      def deactivate(token)
        @context_api.detach(token) if token
      end

      def event(event)
        return false unless @filter.enabled?(event.name)
        span = @trace_api.current_span
        return false unless span
        span.add_event(event.name.to_s, attributes: @mapper.map(event.attributes))
        true
      rescue StandardError
        false
      end

      def flush
        nil
      end

      def shutdown
        nil
      end

      private

      def span_kind(name)
        name.to_s == "funicular.http.request" ? ::OpenTelemetry::Trace::SpanKind::CLIENT : ::OpenTelemetry::Trace::SpanKind::INTERNAL
      end
    end
  end
end
