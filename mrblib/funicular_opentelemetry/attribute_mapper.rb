module Funicular
  module OpenTelemetry
    class AttributeMapper
      MAX_ATTRIBUTES = 24
      MAX_KEY_BYTES = 64
      MAX_STRING_BYTES = 256
      ALLOWED = [
        "funicular.boot.result",
        "funicular.component.child_count",
        "funicular.component.class",
        "funicular.update.reason",
        "funicular.update.changed_key_count",
        "funicular.diff.empty",
        "funicular.durability",
        "funicular.patch.count",
        "funicular.root.replaced",
        "funicular.event_listener.count",
        "funicular.events.phase",
        "funicular.hydration.result",
        "funicular.local_database.enabled",
        "funicular.route.pattern",
        "funicular.route.matched",
        "funicular.navigation.kind",
        "funicular.http.result",
        "funicular.ssr.mode",
        "funicular.runtime",
        "funicular.error.source",
        "funicular.operation.duration_us",
        "http.request.method",
        "http.response.status_code",
        "error.type"
      ].freeze

      def initialize(record_error_message: false, record_error_stack: false)
        @record_error_message = record_error_message
        @record_error_stack = record_error_stack
      end

      def map(attributes, error = nil)
        result = {}
        (attributes || {}).each do |raw_key, value|
          break if result.length >= MAX_ATTRIBUTES
          key = raw_key.to_s
          next unless ALLOWED.include?(key)
          next if key.bytesize > MAX_KEY_BYTES || !scalar?(value)
          value = normalize(key, value)
          result[key] = value unless value.nil?
        end
        if error
          result["error.type"] ||= truncate(error.class.to_s, 128)
          if @record_error_message && error.respond_to?(:message)
            result["exception.message"] = truncate(error.message.to_s, MAX_STRING_BYTES)
          end
          if @record_error_stack && error.respond_to?(:backtrace) && error.backtrace
            result["exception.stacktrace"] = truncate(error.backtrace.join("\n"), 1_024)
          end
        end
        result
      end

      private

      def scalar?(value)
        value.nil? || value == true || value == false || value.is_a?(String) ||
          value.is_a?(Symbol) || value.is_a?(Integer) || value.is_a?(Float)
      end

      def normalize(key, value)
        return nil if value.nil?
        if value.is_a?(Float)
          return nil if value.respond_to?(:finite?) && !value.finite?
          return value
        end
        return value if value.is_a?(Integer) || value == true || value == false

        string = value.to_s
        if key == "funicular.component.class"
          return nil unless component_class?(string)
        elsif key == "funicular.route.pattern"
          return nil if string.include?("?") || string.include?("#") || !string.start_with?("/")
        elsif key == "http.request.method"
          string = string.upcase
          return nil unless ascii_word?(string, 1, 16)
        end
        truncate(string, MAX_STRING_BYTES)
      end

      def component_class?(string)
        parts = string.split("::")
        !parts.empty? && parts.join("::") == string &&
          parts.all? { |part| ascii_word?(part, 1, MAX_STRING_BYTES, identifier: true) }
      end

      def ascii_word?(string, min, max, identifier: false)
        size = string.bytesize
        return false if size < min || size > max
        index = 0
        while index < size
          byte = string.getbyte(index)
          valid = (byte >= 65 && byte <= 90) ||
                  identifier && index > 0 && ((byte >= 97 && byte <= 122) ||
                                              (byte >= 48 && byte <= 57) || byte == 95)
          return false unless valid
          index += 1
        end
        true
      end

      def truncate(string, limit)
        return string if string.bytesize <= limit
        slice = string.byteslice(0, limit).to_s
        if slice.respond_to?(:valid_encoding?)
          slice = slice.byteslice(0, slice.bytesize - 1).to_s until slice.empty? || slice.valid_encoding?
        end
        slice
      end
    end
  end
end
