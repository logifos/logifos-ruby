#!/bin/bash
# The Ruby 4.1 smoke of both trains (logifos-ruby#116), run on the platform
# gem the job downloaded into pkg/: the gem must carry the 4.1 MRI extension,
# and the released Ruby 4.1 must load it as the serving tier.
#
# The interpreter must be the released 4.1: a binary built against it
# exports no ruby_abi_version, which a prerelease interpreter's ABI gate
# looks up first, so a prerelease would fail on a misleading symbol error.
# ruby/setup-ruby's "4.1" resolves to the newest ruby-builder build, which
# lags a release by hours to days; until it is the released one, the job
# builds the released 4.1.0 from the official tarball (sha256 pinned, JITs
# off: no Rust) and runs the smoke on that.

set -euo pipefail

RELEASE=4.1.0
# https://www.ruby-lang.org/en/news/2026/12/25/ruby-4-1-0-released/
TARBALL_SHA256=26d71377347b7d8c608b562684ebdcd052737586da1b0891c4766ec65a6be2d3

released_ruby() {
  ruby -e 'exit(RUBY_PATCHLEVEL.negative? || RUBY_VERSION.match?(/preview|rc/) ? 1 : 0)'
}

if ! released_ruby; then
  echo "setup-ruby's Ruby 4.1 is a prerelease ($(ruby -e 'print RUBY_DESCRIPTION')); building the released $RELEASE"
  work="$(mktemp -d)"
  # Not $work/ruby-$RELEASE: the tarball extracts to that, and configure
  # refuses a prefix equal to the source directory.
  prefix="$work/ruby-$RELEASE-install"
  if [ "$(uname -s)" = Linux ]; then
    sudo apt-get update -qq
    sudo apt-get install -y -qq libssl-dev libyaml-dev libreadline-dev zlib1g-dev libffi-dev >/dev/null
    jobs="$(getconf _NPROCESSORS_ONLN)"
    configure_args=(--disable-install-doc --enable-shared --disable-yjit --disable-zjit)
  else
    brew list openssl@3 >/dev/null 2>&1 || brew install openssl@3 >/dev/null
    brew list libyaml >/dev/null 2>&1 || brew install libyaml >/dev/null
    jobs="$(sysctl -n hw.ncpu)"
    configure_args=(--disable-install-doc --enable-shared --disable-yjit --disable-zjit
      "--with-openssl-dir=$(brew --prefix openssl@3)")
  fi
  curl -fsSL "https://cache.ruby-lang.org/pub/ruby/${RELEASE%.*}/ruby-$RELEASE.tar.gz" -o "$work/ruby.tar.gz"
  if [ "$(uname -s)" = Linux ]; then
    echo "$TARBALL_SHA256  $work/ruby.tar.gz" | sha256sum -c -
  else
    echo "$TARBALL_SHA256  $work/ruby.tar.gz" | shasum -a 256 -c -
  fi
  tar -xzf "$work/ruby.tar.gz" -C "$work"
  (
    cd "$work/ruby-$RELEASE"
    ./configure --prefix="$prefix" "${configure_args[@]}" > "$work/configure.log" 2>&1 || { tail -60 "$work/configure.log"; exit 1; }
    make -j"$jobs" > "$work/make.log" 2>&1 || { tail -80 "$work/make.log"; exit 1; }
    make install > "$work/install.log" 2>&1 || { tail -40 "$work/install.log"; exit 1; }
  )
  export PATH="$prefix/bin:$PATH"
  hash -r
  released_ruby || { echo "::error::the built Ruby is a prerelease"; exit 1; }
  echo "running the smoke on $(ruby -e 'print RUBY_DESCRIPTION')"
fi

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
