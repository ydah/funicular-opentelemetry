# frozen_string_literal: true

require "yaml"

lock = YAML.safe_load_file(File.expand_path("integration.lock.yml", __dir__))
source = lock.fetch("dependencies").fetch("funicular")
repository = ENV.fetch("FUNICULAR_REPOSITORY", source.fetch("repository"))
revision = ENV.fetch("FUNICULAR_REF", source.fetch("revision"))
abort "FUNICULAR_REF must be a full 40-character commit SHA" unless revision.match?(/\A[0-9a-f]{40}\z/)

source "https://rubygems.org"

gem "funicular", git: repository, ref: revision, group: :funicular
gem "opentelemetry-instrumentation-active_record", "0.12.0"
gem "pg", "1.6.3"
gemspec
