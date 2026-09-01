# frozen_string_literal: true

require "rake/testtask"

Rake::TestTask.new(:test) do |task|
  task.libs << "lib" << "mrblib" << "minitest"
  task.pattern = "minitest/**/*_test.rb"
  task.warning = true
end

namespace :test do
  desc "Run browser adapter tests under Funicular's vendored PicoRuby runtime"
  task :pico do
    require "funicular/testing"

    previous_node_path = ENV["NODE_PATH"]
    ENV["NODE_PATH"] = [File.join(__dir__, "test", "support"), previous_node_path].compact.join(File::PATH_SEPARATOR)
    result = Funicular::Testing.run!(
      app_root: __dir__,
      source_dir: File.join(__dir__, "mrblib"),
      test_glob: "test/**/*_test.rb",
      timeout_ms: 60_000
    )
    puts result.output unless result.output.empty?
    puts result.picotest_summary
    abort "PicoRuby OpenTelemetry tests failed" unless result.success? && result.picotest_test_count.positive?
  ensure
    ENV["NODE_PATH"] = previous_node_path
  end

  Rake::TestTask.new(:e2e) do |task|
    task.libs << "lib" << "mrblib" << "minitest"
    task.pattern = "integration/**/*_test.rb"
    task.warning = true
  end
end

desc "Run JavaScript unit tests"
task :test_js do
  sh "node --test js/test/*.test.mjs"
end

desc "Build the committed browser asset"
task :build_js do
  sh "npm run build"
end

task default: [:test, :test_js]
