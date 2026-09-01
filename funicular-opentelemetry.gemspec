# frozen_string_literal: true

require_relative "lib/funicular/opentelemetry/version"

Gem::Specification.new do |spec|
  spec.name = "funicular-opentelemetry"
  spec.version = Funicular::OpenTelemetry::VERSION
  spec.authors = ["Yudai Takada"]
  spec.summary = "OpenTelemetry browser and SSR adapter for Funicular"
  spec.homepage = "https://github.com/ydah/funicular-opentelemetry"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"
  spec.files = Dir["{assets,lib,mrblib,sig}/**/*", "docs/**/*.md", "LICENSE.txt", "README.md", "mrbgem.rake"]
                 .select { |path| File.file?(path) }
  spec.require_paths = ["lib"]

  spec.add_dependency "funicular", ">= 0.5", "< 1.0"
  spec.add_dependency "opentelemetry-api", "~> 1.11"

  spec.add_development_dependency "minitest", "~> 5.25"
  spec.add_development_dependency "opentelemetry-sdk", "~> 1.13"
  spec.add_development_dependency "rake", "~> 13.2"
end
