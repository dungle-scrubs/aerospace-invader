#!/usr/bin/env ruby
require "fileutils"
require "open3"
require "tmpdir"
require "yaml"

script = File.expand_path("check-macos-runners.rb", __dir__)
cases = [
  ["public", "macos-15", true],
  ["public", "macos-26", true],
  ["public", ["self-hosted", "macos"], false],
  ["public", ["self-hosted", "linux"], false],
  ["public", { "labels" => ["self-hosted", "macos"] }, false],
  ["private", "macos-15", false],
  ["private", "macos-latest", false],
  ["private", ["self-hosted", "macos"], true],
  ["private", "macos", false],
  ["public", "ubuntu-latest", true],
  ["private", "ubuntu-latest", true],
  ["public", "${{ inputs.runner }}", false]
]

Dir.mktmpdir("macos-policy") do |dir|
  FileUtils.mkdir_p("#{dir}/.github/workflows")
  check = lambda do |visibility, job, expected|
    File.write("#{dir}/.github/workflows/fixture.yml", { "jobs" => { "test" => job } }.to_yaml)
    output, status = Open3.capture2e({ "REPOSITORY_VISIBILITY" => visibility }, "ruby", script, chdir: dir)
    abort "Unexpected result for #{visibility} #{job.inspect}: #{output}" unless status.success? == expected
  end
  cases.each { |visibility, runner, expected| check.call(visibility, { "runs-on" => runner }, expected) }
  ["public", "private"].each do |visibility|
    [false, true].each do |include_rows|
      matrix = include_rows ? { "include" => [{ "runner" => ["self-hosted", "macos"] }] } : { "runner" => [["self-hosted", "macos"]] }
      check.call(visibility, { "runs-on" => "${{ matrix.runner }}", "strategy" => { "matrix" => matrix } }, visibility == "private")
    end
  end
end
puts "16 macOS runner policy cases passed"
