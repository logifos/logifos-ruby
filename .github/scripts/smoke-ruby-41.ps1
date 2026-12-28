# The Windows Ruby 4.1 smoke of both trains (logifos-ruby#117), run on the
# platform gem the job downloaded into pkg/: the gem must carry the 4.1 MRI
# extension, and the released Ruby 4.1 must load it as the serving tier.
# The Unix twin is smoke-ruby-41.sh.
#
# The interpreter must be the released 4.1: a binary built against it
# exports no ruby_abi_version, which a prerelease interpreter's ABI gate
# looks up first, so a prerelease would fail on a misleading symbol error.
# ruby/setup-ruby's "4.1" is the released 4.1.0 since v1.350.0 (the
# RubyInstaller 4.1.0-1 builds); a prerelease here means the action
# resolved the wrong build, and is refused by name.

$ErrorActionPreference = "Stop"

ruby -e '
  if RUBY_PATCHLEVEL.negative? || RUBY_VERSION.match?(/preview|rc/)
    abort "smoke: #{RUBY_DESCRIPTION} is a prerelease; the released 4.1.0 binary needs the released interpreter (ruby/setup-ruby v1.350.0 ships 4.1.0)"
  end
'
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$unpacked = Join-Path $env:RUNNER_TEMP ("logifos-smoke-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $unpacked | Out-Null
gem unpack pkg/logifos-*.gem --target $unpacked
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$binary = Get-ChildItem -Path $unpacked -Recurse -File |
  Where-Object { $_.FullName -match 'lib[\\/]logifos[\\/]4\.1[\\/]logifos_native\.' } |
  Select-Object -First 1
if (-not $binary) {
  Write-Host "::error::the platform gem carries no Ruby 4.1 binary"
  exit 1
}
Write-Host "Ruby 4.1 binary rides the gem: $($binary.FullName.Substring($unpacked.Length + 1))"

gem install pkg/logifos-*.gem --verbose
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
ruby -e '
  require "logifos"
  abort "smoke: the MRI extension did not load; the ffi cdylib tier served" unless Logifos::Native.extension_loaded?
  puts "Ruby #{RUBY_VERSION} (#{RUBY_PLATFORM}): native binary loaded"
'
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
ruby .github/scripts/test_installed_gem.rb
exit $LASTEXITCODE
