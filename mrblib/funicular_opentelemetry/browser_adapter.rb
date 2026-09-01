module Funicular
  module OpenTelemetry
    class BrowserAdapter
      MAX_TRACKED_SPANS = 10_000

      def initialize(detail_level: :coarse, bridge: Bridge.new,
                     record_error_message: false, record_error_stack: false)
        @filter = Filter.new(detail_level)
        @bridge = bridge
        @mapper = AttributeMapper.new(
          record_error_message: record_error_message,
          record_error_stack: record_error_stack
        )
        @tokens_by_span_id = {}
      end

      def enabled?(name)
        @bridge.ready? && @filter.enabled?(name)
      rescue
        false
      end

      def start(span, parent_state)
        return nil unless @bridge.ready?
        action = @filter.action(span.name)
        return nil if action == :drop
        parent_token = token_from(parent_state)
        if action == :event && parent_token
          state = { mode: :event, parent_token: parent_token, started_at_us: span.started_at_us }
          remember(span, parent_token)
          return state
        end
        token = @bridge.start_span(
          span.name.to_s,
          parent_token,
          @mapper.map(span.attributes),
          span.name.to_s == "funicular.http.request" ? "CLIENT" : "INTERNAL"
        )
        if token
          remember(span, token)
          { mode: :span, token: token }
        end
      rescue
        nil
      end

      def finish(state, span)
        return false unless state
        attributes = @mapper.map(span.attributes, span.error)
        result = if state[:mode] == :event
          duration = span.ended_at_us.to_i - state[:started_at_us].to_i
          attributes["funicular.operation.duration_us"] = duration < 0 ? 0 : duration
          @bridge.add_event(state[:parent_token], span.name.to_s, attributes)
        else
          error = span.error ? error_metadata(span.error) : nil
          @bridge.end_span(state[:token], attributes, span.status.to_s, error)
        end
        forget(span)
        result
      rescue
        forget(span)
        false
      end

      def activate(_state)
        nil
      end

      def deactivate(_token)
        nil
      end

      def event(event)
        return false unless @bridge.ready? && @filter.enabled?(event.name)
        parent_token = if event.respond_to?(:parent_id) && event.parent_id
          @tokens_by_span_id[event.parent_id]
        end
        return @bridge.add_event(parent_token, event.name.to_s, @mapper.map(event.attributes)) if parent_token
        token = @bridge.start_span(event.name.to_s, nil, @mapper.map(event.attributes), "INTERNAL")
        status = event.name.to_s == "funicular.error" || event.name.to_s == "funicular.hydration.fallback" ? "error" : "ok"
        token ? @bridge.end_span(token, {}, status, nil) : false
      rescue
        false
      end

      def inject_http_headers(state, headers, url)
        token = token_from(state)
        return headers unless token
        injected = @bridge.inject(token, url)
        injected.each do |key, value|
          key = key.to_s.downcase
          next unless key == "traceparent" || key == "tracestate"
          next if headers.keys.any? { |existing| existing.to_s.downcase == key }
          headers[key] = value.to_s
        end
        headers
      rescue
        headers
      end

      def flush
        @bridge.force_flush
        nil
      end

      def shutdown
        @bridge.shutdown
        nil
      end

      private

      def token_from(state)
        return nil unless state
        state[:token] || state["token"]
      end

      def error_metadata(error)
        data = { "type" => error.class.to_s }
        mapped = @mapper.map({}, error)
        data["message"] = mapped["exception.message"] if mapped["exception.message"]
        data["stack"] = mapped["exception.stacktrace"] if mapped["exception.stacktrace"]
        data
      end

      def remember(span, token)
        return unless span.respond_to?(:id) && span.id
        return if !@tokens_by_span_id.key?(span.id) && @tokens_by_span_id.length >= MAX_TRACKED_SPANS
        @tokens_by_span_id[span.id] = token
      end

      def forget(span)
        @tokens_by_span_id.delete(span.id) if span.respond_to?(:id) && span.id
      end
    end
  end
end
