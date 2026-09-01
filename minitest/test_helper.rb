# frozen_string_literal: true

require "minitest/autorun"
require "funicular-opentelemetry"

SpanFixture = Struct.new(
  :name,
  :attributes,
  :started_at_us,
  :ended_at_us,
  :status,
  :error,
  :id,
  :parent_id,
  keyword_init: true
)

EventFixture = Struct.new(:name, :attributes, :parent_id, keyword_init: true)
