#!/bin/bash
# Cross-build Ruby 4.1.0 inside the rake-compiler-dock container, before the
# gem build (logifos-ruby#116). Every published
# rbsys/*:docker-rake-compiler-dock-1.13 image carries 4.1.0-preview1 only,
# so the trains build the released 4.1.0 the way rake-compiler-dock's own
# image build does (Dockerfile.mri.erb: the xrubies_build_plan flags per
# platform family and the linux/mingw/darwin post-processing), for the one
# cross host the image carries. Drop this once an rbsys image carries 4.1.0
# (logifos-ruby#118).
#
# The cross-gem action's pre-script: it runs as the mapped user in the
# repository directory before `rake native:$RUBY_TARGET gem`, and again
# if that build falls back to its without-bundler branch, so it is
# idempotent. /usr/local/rake-compiler belongs to rubyuser, hence the sudo.

set -euo pipefail

VERSION=4.1.0
# https://www.ruby-lang.org/en/news/2026/12/25/ruby-4-1-0-released/
TARBALL_SHA256=26d71377347b7d8c608b562684ebdcd052737586da1b0891c4766ec65a6be2d3
RCD=/usr/local/rake-compiler
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ "$(id -un)" != rubyuser ]; then
  exec sudo -u rubyuser -H -- bash "$script_dir/$(basename "${BASH_SOURCE[0]}")"
fi

# The image's rbenv lives on PATH through BASH_ENV only; sudo resets it.
# The rbsys images append an `export RUSTFLAGS="... $RUSTFLAGS"` line to the
# file, which reads unbound under nounset: off while it is sourced.
case ":$PATH:" in
  *:/usr/local/rbenv/shims:*) ;;
  *) set +u; source /etc/rubybashrc; set -u ;;
esac

mapfile -t hosts < <(ls "$RCD/ruby")
[ "${#hosts[@]}" -eq 1 ] || { echo "::error::expected one cross host under $RCD/ruby, found ${hosts[*]}"; exit 1; }
host="${hosts[0]}"
install="$RCD/ruby/$host/ruby-$VERSION"

# The Windows gems stay at 3.2-4.0: magnus 0.9.4 does not compile against
# Ruby 4.1's rb_len_t signatures on LLP64 (logifos-ruby#117); the workflow
# leaves 4.1.0 out of RUBY_CC_VERSION there too.
case "$host" in
  *w64-mingw32)
    echo "Ruby $VERSION cross build skipped for $host: magnus 0.9.4 has no Ruby 4.1 support on LLP64 (logifos-ruby#117)"
    exit 0
    ;;
esac

if find "$install" -name rbconfig.rb 2>/dev/null | grep -q .; then
  echo "Ruby $VERSION cross build present for $host"
  exit 0
fi

# rake-compiler uses sources/ruby-<version>.tar.gz when it is there, and
# downloads the pristine tarball otherwise: the cross-build patches beside
# this script — rake-compiler-dock's `build/patches2/ruby-4.1.0` set as of
# its 4.1.0 pull request (rake-compiler/rake-compiler-dock#226, tracked in
# #222): the two 4.1 cross-build fixes (ruby/ruby#19354, #19376) and the
# musl fix that types the statx file ids with uint32_t/uint64_t
# (ruby/ruby#21211) — ride the source the build extracts.
mkdir -p "$RCD/sources"
tarball="$RCD/sources/ruby-$VERSION.tar.gz"
if [ ! -f "$tarball" ]; then
  work="$(mktemp -d)"
  curl -fsSL "https://cache.ruby-lang.org/pub/ruby/${VERSION%.*}/ruby-$VERSION.tar.gz" -o "$work/ruby-$VERSION.tar.gz"
  echo "$TARBALL_SHA256  $work/ruby-$VERSION.tar.gz" | sha256sum -c -
  tar -xzf "$work/ruby-$VERSION.tar.gz" -C "$work"
  (
    cd "$work/ruby-$VERSION"
    git apply "$script_dir/ruby-$VERSION-cross-build/"*.patch
  )
  tar -czf "$tarball" -C "$work" "ruby-$VERSION"
  rm -rf "$work"
fi

# The image's own flags: -s everywhere but darwin and Windows ARM64; the ucrt
# defines and libraries; the osxcross clang wrapper for darwin.
strip="-s"
cppflags=""
libs=""
cc=""
case "$host" in
  *-apple-darwin) strip=""; cc="$host-clang" ;;
  aarch64-w64-mingw32) strip="" ;;
esac
case "$host" in
  *w64-mingw32)
    cppflags=" -DSIZEOF_RB_LEN_T=8 -D__USE_MINGW_ANSI_STDIO=1"
    libs="-l:libssp.a -lpthread"
    ;;
esac
export CPPFLAGS="$cppflags"
export CFLAGS="-O1 -fno-omit-frame-pointer -fno-fast-math -fstack-protector-strong $strip"
export LDFLAGS="-pipe $strip"
export MAKE="make V=1"
if [ -n "$libs" ]; then export LIBS="$libs"; fi
if [ -n "$cc" ]; then export CC="$cc"; fi

# rake-compiler rides the rbenv ruby the image selects by default (its newest
# bootstrap, which carries the rake-compiler-dock-patched rake-compiler).
rake-compiler cross-ruby VERSION="$VERSION" HOST="$host"

# rake-compiler's post-processing per platform family, scoped to the new
# install (the image applied it to the rubies it carries).
case "$host" in
  *linux*)
    # Link extensions against the static libruby only (rake-compiler-dock#13).
    find "$install" -name libruby.so -delete
    find "$install" -name libruby-static.a | while read -r f; do cp "$f" "${f%-static.a}.a"; done
    find "$install" -name libruby.a | while read -r f; do ar t "$f" | xargs ar d "$f"; done
    find "$install" -name mkmf.rb | while read -r f; do
      sed -i ':a;N;$ba;s/TRY_LINK = [^\n]*\n[^\n]*\n[^\n]*LOCAL_LIBS)/& -lruby-static -lpthread -lrt -ldl -latomic/' "$f"
    done
    ;;
  *mingw*)
    # RubyInstaller installs no libgcc: link it static; and no static libruby.
    find "$install" -name rbconfig.rb | while read -r f; do sed -i 's/."LDFLAGS". = "/&-static-libgcc /' "$f"; done
    find "$install" -name 'lib*-ruby*.dll.a' | while read -r f; do mv "$f" "$(echo "$f" | sed s/.dll//)"; done
    ;;
  *-apple-darwin)
    # -bundle_loader on darwin (ruby/ruby#6193, rake-compiler-dock#87).
    find "$install" -name rbconfig.rb | while read -r f; do
      sed -E -i 's/(\["EXTDLDFLAGS"\] = ".*)(-bundle_loader)/\1-Wl,-flat_namespace \2/' "$f"
    done
    ;;
esac

# update-config keys the preview1 build and this one alike (<host>-4.1.0);
# the sorted glob visits ruby-4.1.0 after ruby-4.1.0-preview1, so the
# released build must be the one the key names.
if ! grep -E "^rbconfig-[^:]+-4\.1\.0: .*ruby-4\.1\.0/" "$RCD/config.yml" >/dev/null; then
  echo "::error::$RCD/config.yml does not name the Ruby $VERSION cross build"
  exit 1
fi
echo "Ruby $VERSION cross build installed for $host: $(ls "$RCD/ruby/$host" | tr '\n' ' ')"
