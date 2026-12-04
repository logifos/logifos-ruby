# frozen_string_literal: true

require "bundler/gem_tasks"

begin
  require "rspec/core/rake_task"
rescue LoadError
  # RSpec not available in this environment
end

require "rdoc/task"
require "rubygems/package_task"

begin
  require "opal/rspec/rake_task"
rescue LoadError, NoMethodError
  # Opal not available or incompatible with current Ruby version
end

GEMSPEC = Gem::Specification.load("logifos.gemspec")

# Load rake tasks from rakelib/
Dir.glob("rakelib/*.rake").each { |r| load r }

desc "Run all tests"
RSpec::Core::RakeTask.new(:spec)

namespace :spec do
  desc "Run unit tests only"
  RSpec::Core::RakeTask.new(:unit) do |task|
    task.pattern = "spec/logifos/**/*_spec.rb"
  end

  if defined?(Opal::RSpec::RakeTask)
    desc "Run Opal (JavaScript) tests"
    Opal::RSpec::RakeTask.new(:opal) do |task|
      task.append_path "lib"
    end
  end
end

RDoc::Task.new do |rdoc|
  rdoc.rdoc_dir = "rdoc"
  rdoc.title = "Logifos"
  rdoc.options << "--line-numbers"
  rdoc.rdoc_files.include("README.adoc")
  rdoc.rdoc_files.include("lib/**/*.rb")
end

desc "Print LOC statistics"
task :stat do
  %w[lib spec example].each do |dir|
    next unless Dir.exist?(dir)

    loc = `find #{dir} -name "*.rb" | xargs wc -l | grep 'total'`.split.first.to_i
    printf("%<dir>20s %<loc>d\n", dir: dir, loc: loc)
  end
end

# ===== Native Gem Building =====
namespace :gem do
  desc "Build source gem (compile on install)"
  task "native:any" do
    sh "rake gem:platform:any gem"
  end

  # Vendor the pure-portable cdylib into PLATFORM gems (TODO.perf/9):
  # the ruby (source) gem stays binary-free; each cross-gem carries its
  # own triple's liblogifos next to the extension for the ffi tier
  # (MRI resilience fallback, TruffleRuby native).
  desc "Build ext/logifos_cdylib for the active cross target and vendor it"
  task "vendor_cdylib" do
    triplet = ENV["CARGO_BUILD_TARGET"] || ENV.fetch("RUST_TARGET", nil)
    args = ["cargo", "build", "--release", "-p", "logifos_cdylib"]
    args += ["--target", triplet] if triplet
    sh(*args)
    dir = triplet ? "target/#{triplet}/release" : "target/release"
    name = %w[liblogifos.so liblogifos.dylib logifos.dll]
           .map { |n| File.join(dir, n) }
           .find { |f| File.file?(f) }
    raise "cdylib not found under #{dir}" unless name

    cp name, "lib/logifos/native/"
  end

  desc "Define the gem task to build on any platform (compile on install)"
  task "platform:any" do
    spec = Gem::Specification.load("logifos.gemspec").dup
    task = Gem::PackageTask.new(spec)
    task.define
  end
end

task default: :spec
