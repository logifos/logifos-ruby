# frozen_string_literal: true

source "https://rubygems.org"

gemspec

group :development, :test do
  gem "benchmark", require: false
  gem "rake", "~> 13.0"
  gem "rake-compiler", "~> 1.2"
  # rdoc left the default gems in Ruby 4.0; the Rakefile loads rdoc/task.
  gem "rdoc", "~> 6.0"
  gem "rspec", "~> 3.13"
  gem "rubocop", "~> 1.0", require: false
  gem "rubocop-rake", "~> 0.7", require: false
  gem "rubocop-rspec", "~> 3.0", require: false
  # PNG conversion (logifos-ruby#128): opt-in at runtime, present here so the
  # conversion specs run wherever svgpng's native package is available.
  gem "svgpng", "~> 0.1"
end
