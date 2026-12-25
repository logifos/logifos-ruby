# frozen_string_literal: true

# The two-tier guard of the cross-gem train (logifos-ruby#20): every
# platform gem carries the MRI extension for each supported Ruby and the
# portable cdylib for the ffi tier, on every platform the matrix builds —
# not only the six the smoke jobs install (#15 shipped gems with neither).
# The source gem compiles the extension on install and the x64-mingw32
# stub is lib-only by design; neither carries an engine.

require "rubygems/package"

RUBY_VERSIONS = %w[3.2 3.3 3.4 4.0 4.1].freeze
ENGINELESS = %w[ruby x64-mingw32].freeze
# Windows ARM64 has no Ruby 3.2 or 3.3 build: rake-compiler finds no rbconfig
# for them and builds the extension for 3.4, 4.0 and 4.1 alone. Those Rubies
# load the vendored cdylib through the ffi tier. The Windows gems carry no
# 4.1 binary yet: magnus 0.9.4 does not compile against Ruby 4.1's rb_len_t
# signatures on LLP64 (logifos-ruby#117).
EXTENSION_VERSIONS = {
  "x64-mingw-ucrt" => %w[3.2 3.3 3.4 4.0],
  "aarch64-mingw-ucrt" => %w[3.4 4.0]
}.freeze
# The extension takes the Ruby build's DLEXT (so on Linux and mingw, bundle
# on darwin); the cdylib keeps the name cargo gives it.
EXTENSION = {
  "linux" => ["so", "liblogifos.so"],
  "darwin" => ["bundle", "liblogifos.dylib"],
  "mingw" => ["so", "logifos.dll"]
}.freeze

gems = ARGV.flat_map do |pattern|
  File.directory?(pattern) ? Dir.glob(File.join(pattern, "*.gem")) : Dir.glob(pattern)
end
abort "guard: no gem matches #{ARGV.join(" ")}" if gems.empty?

failures = gems.flat_map do |gem|
  spec = Gem::Package.new(gem).spec
  platform = spec.platform.to_s
  next [] if ENGINELESS.include?(platform)

  family = EXTENSION.find { |name, _| platform.include?(name) }
  abort "guard: #{File.basename(gem)} has an unknown platform #{platform}" unless family

  extension, cdylib = family[1]
  versions = EXTENSION_VERSIONS.fetch(platform, RUBY_VERSIONS)
  expected = versions.map { |version| "lib/logifos/#{version}/logifos_native.#{extension}" }
  expected << "lib/logifos/native/#{cdylib}"
  missing = expected.reject { |path| spec.files.include?(path) }
  if missing.empty?
    versions = versions.join(", ")
    puts "guard: #{File.basename(gem)} carries logifos_native.#{extension} for Ruby #{versions} and #{cdylib}"
    next []
  end

  carried = spec.files.grep(/logifos_native|liblogifos|logifos\.dll/).join(" ")
  carried = "no native files" if carried.empty?
  missing.map do |path|
    "::error file=#{gem}::#{File.basename(gem)} lacks #{path}; carried: #{carried}"
  end
end

puts failures
exit(failures.empty? ? 0 : 1)
