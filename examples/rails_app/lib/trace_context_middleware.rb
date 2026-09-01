# frozen_string_literal: true

require "opentelemetry-api"

module FunicularOpenTelemetryExample
  class TraceContextMiddleware
    PROPAGATOR = OpenTelemetry::Trace::Propagation::TraceContext::TextMapPropagator.new

    def initialize(app, tracer:)
      @app = app
      @tracer = tracer
    end

    def call(env)
      carrier = {
        "traceparent" => env["HTTP_TRACEPARENT"],
        "tracestate" => env["HTTP_TRACESTATE"]
      }.compact
      parent = PROPAGATOR.extract(carrier)
      span = @tracer.start_span(
        "rack.request",
        with_parent: parent,
        kind: OpenTelemetry::Trace::SpanKind::SERVER,
        attributes: { "http.request.method" => env.fetch("REQUEST_METHOD"), "http.route" => "/greet" }
      )
      token = OpenTelemetry::Context.attach(
        OpenTelemetry::Trace.context_with_span(span, parent_context: parent)
      )
      @app.call(env)
    ensure
      OpenTelemetry::Context.detach(token) if token
      span&.finish
    end
  end
end
