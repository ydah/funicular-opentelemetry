# frozen_string_literal: true

require "uri"

module Funicular
  module OpenTelemetry
    class ConfigurationError < ArgumentError; end

    class BrowserConfiguration
      DETAIL_LEVELS = %i[coarse component verbose].freeze
      MODES = %i[standalone].freeze
      HEADER_NAME = /\A[!#$%&'*+.^_`|~0-9A-Za-z-]+\z/

      attr_accessor :enabled, :otlp_endpoint, :service_timeout_ms,
                    :same_origin_propagation, :record_error_message,
                    :record_error_stack
      attr_reader :mode, :public_headers, :sample_ratio, :detail_level,
                  :propagate_to, :max_active_spans, :max_span_age_ms

      def initialize(parent)
        @parent = parent
        @enabled = false
        @mode = :standalone
        @public_headers = {}
        @sample_ratio = 0.1
        @detail_level = :coarse
        @same_origin_propagation = true
        @propagate_to = []
        @max_active_spans = 2_048
        @max_span_age_ms = 300_000
        @service_timeout_ms = 5_000
        @record_error_message = false
        @record_error_stack = false
      end

      def mode=(value)
        value = value.to_sym
        raise ConfigurationError, "unsupported browser mode" unless MODES.include?(value)
        @mode = value
      end

      def public_headers=(value)
        @public_headers = value || {}
      end

      def sample_ratio=(value)
        @sample_ratio = Float(value)
      rescue ArgumentError, TypeError
        raise ConfigurationError, "sample_ratio must be numeric"
      end

      def detail_level=(value)
        value = value.to_sym
        raise ConfigurationError, "invalid detail_level" unless DETAIL_LEVELS.include?(value)
        @detail_level = value
      end

      def propagate_to=(origins)
        @propagate_to = Array(origins)
      end

      def max_active_spans=(value)
        @max_active_spans = Integer(value)
      rescue ArgumentError, TypeError
        raise ConfigurationError, "max_active_spans must be an integer"
      end

      def max_span_age_ms=(value)
        @max_span_age_ms = Integer(value)
      rescue ArgumentError, TypeError
        raise ConfigurationError, "max_span_age_ms must be an integer"
      end

      def validate!
        raise ConfigurationError, "OTLP endpoint is required" if otlp_endpoint.to_s.empty?
        endpoint = parse_url(otlp_endpoint, endpoint: true)
        unless endpoint.scheme == "https" || local_development_http?(endpoint)
          raise ConfigurationError, "OTLP endpoint must use HTTPS"
        end
        raise ConfigurationError, "sample_ratio must be between 0 and 1" unless (0.0..1.0).cover?(sample_ratio)
        raise ConfigurationError, "max_active_spans must be between 16 and 10000" unless (16..10_000).cover?(max_active_spans)
        raise ConfigurationError, "max_span_age_ms must be between 1000 and 3600000" unless (1_000..3_600_000).cover?(max_span_age_ms)
        raise ConfigurationError, "export timeout must be between 100 and 60000" unless (100..60_000).cover?(Integer(service_timeout_ms))
        validate_headers!
        @propagate_to = propagate_to.map { |origin| normalize_origin(origin) }.uniq
        true
      rescue URI::InvalidURIError
        raise ConfigurationError, "invalid URL configuration"
      end

      def to_h
        {
          "enabled" => true,
          "mode" => mode.to_s,
          "exporter" => {
            "endpoint" => otlp_endpoint.to_s,
            "public_headers" => public_headers.transform_keys(&:to_s),
            "timeout_ms" => Integer(service_timeout_ms)
          },
          "tracing" => {
            "sample_ratio" => sample_ratio,
            "detail_level" => detail_level.to_s,
            "max_active_spans" => max_active_spans,
            "max_span_age_ms" => max_span_age_ms
          },
          "propagation" => {
            "same_origin" => !!same_origin_propagation,
            "origins" => propagate_to
          },
          "privacy" => {
            "record_error_message" => !!record_error_message,
            "record_error_stack" => !!record_error_stack,
            "baggage" => false
          }
        }
      end

      def inspect
        "#<#{self.class} enabled=#{!!enabled} mode=#{mode.inspect} public_headers=#{public_headers.length}>"
      end

      private

      def parse_url(value, endpoint: false)
        uri = URI.parse(value.to_s)
        raise ConfigurationError, "URL must be absolute" unless %w[http https].include?(uri.scheme) && uri.host
        raise ConfigurationError, "URL userinfo is not allowed" if uri.userinfo
        raise ConfigurationError, "URL query or fragment is not allowed" if endpoint && (uri.query || uri.fragment)
        uri
      end

      def local_development_http?(uri)
        return false unless uri.scheme == "http"
        return false unless %w[development test].include?(@parent.environment.to_s)
        uri.host == "localhost" || uri.host == "127.0.0.1" || uri.host == "[::1]"
      end

      def normalize_origin(value)
        raise ConfigurationError, "origin wildcard is not allowed" if value.to_s.include?("*")
        uri = parse_url(value)
        raise ConfigurationError, "origin must not contain path, query, or fragment" unless ["", "/"].include?(uri.path.to_s) && !uri.query && !uri.fragment
        default_port = (uri.scheme == "https" ? 443 : 80)
        port = uri.port == default_port ? "" : ":#{uri.port}"
        "#{uri.scheme}://#{uri.host.downcase}#{port}"
      end

      def validate_headers!
        raise ConfigurationError, "public_headers must be a Hash" unless public_headers.is_a?(Hash)
        raise ConfigurationError, "too many public headers" if public_headers.length > 16
        public_headers.each do |key, value|
          key = key.to_s
          value = value.to_s
          raise ConfigurationError, "invalid public header name" unless key.match?(HEADER_NAME) && key.bytesize <= 128
          raise ConfigurationError, "invalid public header value" if value.empty? || value.bytesize > 1_024 || value.match?(/[\r\n]/)
        end
      end
    end

    class ServerConfiguration
      DETAIL_LEVELS = %i[coarse component verbose].freeze

      attr_accessor :enabled
      attr_reader :detail_level

      def initialize
        @enabled = false
        @detail_level = :component
      end

      def detail_level=(value)
        value = value.to_sym
        raise ConfigurationError, "invalid server detail_level" unless DETAIL_LEVELS.include?(value)
        @detail_level = value
      end
    end

    class Configuration
      MAX_ENCODED_PAYLOAD_BYTES = 8_192

      attr_accessor :service_name, :service_version, :environment
      attr_reader :browser_configuration, :server_configuration

      def initialize
        @environment = "development"
        @browser_configuration = BrowserConfiguration.new(self)
        @server_configuration = ServerConfiguration.new
      end

      def browser
        yield browser_configuration if block_given?
        browser_configuration
      end

      def server
        yield server_configuration if block_given?
        server_configuration
      end

      def validate_common!
        name = service_name.to_s
        raise ConfigurationError, "service_name is required" if name.empty?
        raise ConfigurationError, "service_name is too long" if name.bytesize > 128
        raise ConfigurationError, "service_version is too long" if service_version.to_s.bytesize > 128
        raise ConfigurationError, "environment is too long" if environment.to_s.bytesize > 128
        true
      end

      def browser_payload
        validate_common!
        browser_configuration.validate!
        {
          "schema_version" => 1,
          "service" => {
            "name" => service_name.to_s,
            "version" => service_version&.to_s,
            "environment" => environment&.to_s
          }
        }.merge(browser_configuration.to_h)
      end
    end
  end
end
