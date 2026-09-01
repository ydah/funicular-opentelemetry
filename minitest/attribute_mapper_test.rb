# frozen_string_literal: true

require_relative "test_helper"
require_relative "../mrblib/funicular_opentelemetry/attribute_mapper"

class AttributeMapperTest < Minitest::Test
  def setup
    @mapper = Funicular::OpenTelemetry::AttributeMapper.new
  end

  def test_maps_only_allowlisted_scalars
    mapped = @mapper.map(
      "funicular.component.class" => "Products::Index",
      "funicular.patch.count" => 3,
      "state" => { secret: true },
      "url.full" => "https://example/private"
    )
    assert_equal({
      "funicular.component.class" => "Products::Index",
      "funicular.patch.count" => 3
    }, mapped)
  end

  def test_maps_every_safe_attribute_emitted_by_funicular_schema_v1
    attributes = {
      "funicular.boot.result" => "started",
      "funicular.component.child_count" => 2,
      "funicular.component.class" => "Products::Index",
      "funicular.diff.empty" => true,
      "funicular.durability" => "strict",
      "funicular.error.source" => "http_callback",
      "funicular.event_listener.count" => 3,
      "funicular.events.phase" => "bind",
      "funicular.http.result" => "response",
      "funicular.hydration.result" => "reused",
      "funicular.local_database.enabled" => false,
      "funicular.navigation.kind" => "initial",
      "funicular.patch.count" => 4,
      "funicular.root.replaced" => false,
      "funicular.route.matched" => true,
      "funicular.route.pattern" => "/products/:id",
      "funicular.ssr.mode" => "route",
      "funicular.update.changed_key_count" => 1,
      "funicular.update.reason" => "state",
      "http.request.method" => "get",
      "http.response.status_code" => 200,
      "error.type" => "RuntimeError"
    }

    expected = attributes.merge("http.request.method" => "GET")
    assert_equal expected, @mapper.map(attributes)
  end

  def test_rejects_dynamic_component_and_raw_route
    mapped = @mapper.map(
      "funicular.component.class" => "#<Class:0x123>",
      "funicular.route.pattern" => "/users?token=secret",
      "http.request.method" => "GET1"
    )
    assert_empty mapped
  end

  def test_error_message_and_stack_are_off_by_default
    mapped = @mapper.map({}, RuntimeError.new("secret"))
    assert_equal "RuntimeError", mapped["error.type"]
    refute mapped.key?("exception.message")
    refute mapped.key?("exception.stacktrace")
  end

  def test_caps_attributes_and_strings
    attributes = 30.times.to_h { |i| ["funicular.patch.count", i] }
    assert_operator @mapper.map(attributes).length, :<=, 24
    mapped = @mapper.map("funicular.route.pattern" => "/#{"a" * 500}")
    assert_operator mapped["funicular.route.pattern"].bytesize, :<=, 256
  end
end
