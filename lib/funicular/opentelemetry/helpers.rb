# frozen_string_literal: true

require "base64"
require "cgi"
require "json"

module Funicular
  module OpenTelemetry
    module Helpers
      META_NAME = "funicular-opentelemetry-config"

      def funicular_opentelemetry_config_tag
        config = Funicular::OpenTelemetry.configuration
        return "" unless config.browser.enabled

        encoded = Base64.urlsafe_encode64(JSON.generate(config.browser_payload), padding: false)
        if encoded.bytesize > Configuration::MAX_ENCODED_PAYLOAD_BYTES
          raise ConfigurationError, "browser configuration exceeds 8192 bytes"
        end

        if respond_to?(:tag)
          tag.meta(name: META_NAME, content: encoded)
        else
          %(<meta name="#{META_NAME}" content="#{CGI.escapeHTML(encoded)}">)
        end
      end
    end
  end
end
