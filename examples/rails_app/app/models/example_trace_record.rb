# frozen_string_literal: true

class ExampleTraceRecord < ActiveRecord::Base
  def self.probe
    limit(1).load
  end
end
