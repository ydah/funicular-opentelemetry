module Funicular
  module OpenTelemetry
    class Filter
      COARSE = [
        "funicular.boot",
        "funicular.navigation",
        "funicular.http.request",
        "funicular.hydration.fallback",
        "funicular.error"
      ].freeze
      COMPONENT = [
        "funicular.component.mount",
        "funicular.component.hydrate",
        "funicular.component.update"
      ].freeze
      FINE = [
        "funicular.component.render",
        "funicular.vdom.diff",
        "funicular.dom.patch",
        "funicular.events.rebind"
      ].freeze
      SERVER_ONLY = ["funicular.ssr.render"].freeze

      def initialize(detail_level, server: false)
        @detail_level = detail_level.to_sym
        @server = server
        raise ArgumentError, "invalid detail level" unless %i[coarse component verbose].include?(@detail_level)
      end

      def action(name)
        name = name.to_s
        return :span if COARSE.include?(name)
        return :span if @server && SERVER_ONLY.include?(name)
        return :drop if SERVER_ONLY.include?(name)
        return :span if @detail_level == :verbose && built_in?(name)
        return :span if @detail_level == :component && COMPONENT.include?(name)
        return :event if @detail_level == :component && FINE.include?(name)
        :drop
      end

      def enabled?(name)
        action(name) != :drop
      end

      private

      def built_in?(name)
        COARSE.include?(name) || COMPONENT.include?(name) || FINE.include?(name) || SERVER_ONLY.include?(name)
      end
    end
  end
end
