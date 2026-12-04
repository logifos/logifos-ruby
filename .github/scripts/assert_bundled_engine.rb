# frozen_string_literal: true

# The two-tier guard of the cross-gem train (logifos-ruby#20): every
# platform gem carries the MRI extension for each supported Ruby and the
# portable cdylib for the ffi tier, on every platform the matrix builds —
# not only the six the smoke jobs install (#15 shipped gems with neither).
# The source gem compiles the extension on install and the x64-mingw32
# stub is lib-only by design; neither carries an engine.

require "rubygems/package"

RUBY_VERSIONS = %w[3.2 3.3 3.4 4.0].freeze
ENGINELESS = %w[ruby x64-mingw32].freeze
EXTENSION = { "linux" => ["so", "liblogifos.so"], "darwin" => ["bundle", "liblogifos.dylib"], "mingw" => ["dll", "logifos.dll"] }.freeze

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
  expected = RUBY_VERSIONS.map { |version| "lib/logifos/#{version}/logifos_native.#{extension}" }
  expected << "lib/logifos/native/#{cdylib}"
  missing = expected.reject { |path| spec.files.include?(path) }
  if missing.empty?
    puts "guard: #{File.basename(gem)} carries logifos_native.#{extension} for Ruby #{RUBY_VERSIONS.join(", ")} and #{cdylib}"
    next []
  end

  carried = spec.files.grep(/logifos_native|liblogifos|logifos\.dll/)
  missing.map do |path|
    "::error file=#{gem}::#{File.basename(gem)} lacks #{path}; carried: #{carried.empty? ? "no native files" : carried.join(" ")}"
  end
end

puts failures
exit(failures.empty? ? 0 : 1)
