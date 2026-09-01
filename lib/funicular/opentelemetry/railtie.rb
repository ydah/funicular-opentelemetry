# frozen_string_literal: true

require "rails/railtie"

module Funicular
  module OpenTelemetry
    class Railtie < Rails::Railtie
      initializer "funicular-opentelemetry.helpers" do
        ActiveSupport.on_load(:action_view) { include Funicular::OpenTelemetry::Helpers }
      end
    end
  end
end
