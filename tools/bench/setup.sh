#!/bin/bash
# Re-creates the cross-build bench under /tmp on the Windows machine: Zig 0.17.1, the macOS 15.5 SDK with its link
# layout restored, and the two source trees xb.sh builds. Then runs xb.sh and the run.sh regression.
# Usage: bash tools/bench/setup.sh          (needs curl, unzip, xz, tar, node, gh)
# Everything it downloads goes into its own directory under /tmp and is verified against the checksum written here.
set -eu

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(cygpath -m /tmp)"
ZIGVER=0.17.1
ZIGSHA=b03f477a1943673e02aca0f570e8030dffd536ce1f45cbc4d3326ec31159562e
SDKSHA=5096f730e9935adbd99d4bb082c3c6c01c077d966405ee4ae45705521476332e
check() { [ "$(sha256sum "$1" | cut -d' ' -f1)" = "$2" ] || { echo "checksum mismatch: $1" >&2; exit 1; }; }

# ---- Zig
mkdir -p /tmp/zig-dl /tmp/zig
if [ ! -x "/tmp/zig/zig-x86_64-windows-$ZIGVER/zig.exe" ]; then
    [ -f /tmp/zig-dl/zig-x86_64-windows-$ZIGVER.zip ] || curl -sS -L --retry 3 -C - -A "Mozilla/5.0" \
        -o /tmp/zig-dl/zig-x86_64-windows-$ZIGVER.zip "https://ziglang.org/download/$ZIGVER/zig-x86_64-windows-$ZIGVER.zip"
    check /tmp/zig-dl/zig-x86_64-windows-$ZIGVER.zip "$ZIGSHA"
    ( cd /tmp/zig && unzip -q -o /tmp/zig-dl/zig-x86_64-windows-$ZIGVER.zip )
fi
# Zig puts its own Darwin headers ahead of everything; with them gone the SDK's are the only ones.
ZD=/tmp/zig/zig-x86_64-windows-$ZIGVER/lib/libc/include
[ -d "$ZD/any-darwin-any" ] && mv "$ZD/any-darwin-any" "$ZD/any-darwin-any.off"

# ---- SDK: a public mirror of the macOS 15.5 SDK, fetched through the GitHub API (github.com itself is not reachable)
mkdir -p /tmp/osxsdk-dl /tmp/osxsdk
if [ ! -f /tmp/osxsdk/MacOSX15.5.sdk/usr/include/stdio.h ]; then
    [ -f /tmp/osxsdk-dl/MacOSX15.5.tar.xz ] || gh api -H "Accept: application/octet-stream" \
        "repos/alexey-lysiuk/macos-sdk/releases/assets/312339603" > /tmp/osxsdk-dl/MacOSX15.5.tar.xz
    check /tmp/osxsdk-dl/MacOSX15.5.tar.xz "$SDKSHA"
    ( cd /tmp/osxsdk && xz -dc /tmp/osxsdk-dl/MacOSX15.5.tar.xz | tar -tf - 2>/dev/null | grep '^l' > /tmp/osxsdk-dl/sdk-symlinks.txt )
    ( cd /tmp/osxsdk && xz -dc /tmp/osxsdk-dl/MacOSX15.5.tar.xz | tar -xf - 2>/dev/null ) || true   # symlinks fail; restored next
    node "$ROOT/tools/bench/mkjunction.js" "$TMP/osxsdk/MacOSX15.5.sdk"
    node "$ROOT/tools/bench/mksymlinks.js" "$TMP/osxsdk/MacOSX15.5.sdk" /tmp/osxsdk-dl/sdk-symlinks.txt
fi
# stock clang cannot parse the enum forward declarations Apple's clang accepts; the portable branch reads the same
CF="$TMP/osxsdk/MacOSX15.5.sdk/System/Library/Frameworks/CoreFoundation.framework/Versions/A/Headers/CFAvailability.h"
grep -q '^#if 0 /\* scratch copy' "$CF" || sed -i 's/^#if __CF_ENUM_FIXED_IS_AVAILABLE$/#if 0 \/* scratch copy: stock clang cannot parse the Apple-clang enum forward declarations *\//' "$CF"

# ---- source trees: pristine upstream, and upstream with the port patch (the one that is built)
rm -rf /tmp/xbuild/src /tmp/xbuild/patched
cp -R "$ROOT/route-b/upstream" /tmp/xbuild/src
cp -R "$ROOT/route-b/upstream" /tmp/xbuild/patched
cp "$ROOT"/route-b/patched/rm_macos/gp108_rm_host.h "$ROOT"/route-b/patched/rm_macos/macos_nv_os.c "$ROOT"/route-b/patched/rm_macos/gp108_rmd.c /tmp/xbuild/patched/rm_macos/
rm -f /tmp/xbuild/patched/nul

echo "== cross-build"
bash "$ROOT/tools/bench/xb.sh" all /tmp/xbuild/patched
echo "== structure of what came out"
node "$ROOT/tools/bench/macho.js" /tmp/xbuild/patched/build-rmd/gp108-rmd | sed -n '1,6p'
echo "== run.sh regression"
bash "$ROOT/tools/bench/runsh-test/run.sh" | tail -3
