# frozen_string_literal: true

require_relative "test_helper"
require_relative "../mrblib/funicular_opentelemetry/filter"

class FilterTest < Minitest::Test
  def test_coarse
    filter = Funicular::OpenTelemetry::Filter.new(:coarse)
    assert_equal :span, filter.action("funicular.http.request")
    assert_equal :drop, filter.action("funicular.component.update")
    assert_equal :drop, filter.action("funicular.ssr.render")
  end

  def test_component
    filter = Funicular::OpenTelemetry::Filter.new(:component)
    assert_equal :span, filter.action("funicular.component.update")
    assert_equal :event, filter.action("funicular.dom.patch")
  end

  def test_verbose
    filter = Funicular::OpenTelemetry::Filter.new(:verbose)
    assert_equal :span, filter.action("funicular.dom.patch")
    assert_equal :drop, filter.action("custom.operation")
  end

  def test_server_includes_ssr
    filter = Funicular::OpenTelemetry::Filter.new(:coarse, server: true)
    assert_equal :span, filter.action("funicular.ssr.render")
  end
end
