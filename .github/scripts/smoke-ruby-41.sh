#!/bin/bash
# The Ruby 4.1 smoke of both trains (logifos-ruby#116), run on the platform
# gem the job downloaded into pkg/: the gem must carry the 4.1 MRI extension,
# and the released Ruby 4.1 must load it as the serving tier.
#
# The interpreter must be the released 4.1: a binary built against it
# exports no ruby_abi_version, which a prerelease interpreter's ABI gate
# looks up first, so a prerelease would fail on a misleading symbol error.
# ruby/setup-ruby's "4.1" is the released 4.1.0 since v1.350.0; a prerelease
# here means the action resolved the wrong build, and is refused by name.

set -euo pipefail

ruby -e '
  if RUBY_PATCHLEVEL.negative? || RUBY_VERSION.match?(/preview|rc/)
    abort "smoke: #{RUBY_DESCRIPTION} is a prerelease; the released 4.1.0 binary needs the released interpreter (ruby/setup-ruby v1.350.0 ships 4.1.0)"
  end
'

unpacked="$(mktemp -d)"
gem unpack pkg/logifos-*.gem --target "$unpacked"
binary="$(find "$unpacked" -path '*/lib/logifos/4.1/logifos_native.*')"
if [ -z "$binary" ]; then
  echo "::error::the platform gem carries no Ruby 4.1 binary"
  exit 1
fi
echo "Ruby 4.1 binary rides the gem: ${binary#"$unpacked"/}"

gem install pkg/logifos-*.gem --verbose
ruby -e '
  require "logifos"
  abort "smoke: the MRI extension did not load; the ffi cdylib tier served" unless Logifos::Native.extension_loaded?
  puts "Ruby #{RUBY_VERSION} (#{RUBY_PLATFORM}): native binary loaded"
'
ruby .github/scripts/test_installed_gem.rb
