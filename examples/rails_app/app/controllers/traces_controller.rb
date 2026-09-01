# frozen_string_literal: true

require "funicular/ssr"
require "opentelemetry-api"

class TracesController < ActionController::Base
  class << self
    attr_accessor :tracer
  end

  def show
    tracer = self.class.tracer || OpenTelemetry.tracer_provider.tracer(name: "rails-example")
    parent = OpenTelemetry::Context.current
    span = tracer.start_span(
      "rails.controller.action",
      with_parent: parent,
      kind: OpenTelemetry::Trace::SpanKind::INTERNAL,
      attributes: { "code.function.name" => "TracesController#show" }
    )
    token = OpenTelemetry::Context.attach(
      OpenTelemetry::Trace.context_with_span(span, parent_context: parent)
    )
    result = Funicular::SSR.render(
      path: request.path,
      state: { title: "Rails endpoint" },
      source_dir: File.expand_path("../funicular", __dir__)
    )
    render html: result[:html].html_safe
  ensure
    OpenTelemetry::Context.detach(token) if token
    span&.finish
  end
end
