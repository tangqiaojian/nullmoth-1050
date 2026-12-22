#!/bin/bash
# Assembles kit/gp1050-kit/ from its parts and writes gp1050-kit-<date>.zip next to it. Run from Git Bash on the Windows
# machine this project lives on. The one path outside the project belongs to the cross-build bench there (see
# tools/bench/README.md):
#   /tmp/xbuild/patched      upstream v2.0.0 with the port patch, after xb.sh compiled the probe and the daemon for macOS
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KIT="$ROOT/kit/gp1050-kit"
XB=/tmp/xbuild/patched
KEXT="$ROOT/prebuilt-upstream/GP108Bridge.kext"          # from the author's v1.1.0 package; see findings.md section 3
KEXT_BIN_SHA=7c944e1737606b55fff410f6fcadaf2c9fcf6bad162485f0fec1d072937d3e0f
PATCHNAME=0001-query-the-chip-facts-instead-of-the-MX250-constants.patch

for f in "$XB/build/gp108-probe" "$XB/build-rmd/gp108-rmd" "$KEXT/Contents/MacOS/GP108Bridge" "$KEXT/Contents/Info.plist" \
         "$ROOT/route-b/third_party/nv_rm_freebsd/src/nvidia/nv-kernel.o" \
         "$ROOT/docs/findings.md" "$ROOT/docs/plan.md" "$ROOT/docs/results.md"; do
    [ -f "$f" ] || { echo "missing: $f" >&2; exit 1; }
done
[ "$(sha256sum "$KEXT/Contents/MacOS/GP108Bridge" | cut -d' ' -f1)" = "$KEXT_BIN_SHA" ] \
    || { echo "prebuilt-upstream/GP108Bridge.kext is not the binary that was checked against the source" >&2; exit 1; }
cmp -s "$KEXT/Contents/Info.plist" "$ROOT/route-b/upstream/kext/Info.plist" \
    || { echo "the prebuilt kext's Info.plist is no longer identical to v2.0.0's" >&2; exit 1; }
# the patched sources the binaries were built from must be the ones in the kit
for f in gp108_rm_host.h macos_nv_os.c gp108_rmd.c; do
    cmp -s "$ROOT/route-b/patched/rm_macos/$f" "$XB/rm_macos/$f" || { echo "route-b/patched and the build tree differ: $f" >&2; exit 1; }
done
bash "$ROOT/tools/bench/runsh-test/run.sh" > /tmp/make-kit-regression.txt 2>&1 \
    || { echo "run.sh does not pass its regression run; see /tmp/make-kit-regression.txt" >&2; exit 1; }

rm -rf "$KIT"
mkdir -p "$KIT/prebuilt/GP108Bridge.kext/Contents/MacOS" "$KIT/nvidia-470" "$KIT/build" "$KIT/patches" "$KIT/docs"
cp "$ROOT/kit-src/run.sh" "$ROOT/kit-src/README.txt" "$KIT/"
# the kext is two files; the unpacked package also carries "._" metadata sidecars that have no business in an EFI
cp "$KEXT/Contents/Info.plist" "$KIT/prebuilt/GP108Bridge.kext/Contents/Info.plist"
cp "$KEXT/Contents/MacOS/GP108Bridge" "$KIT/prebuilt/GP108Bridge.kext/Contents/MacOS/GP108Bridge"
cp "$XB/build/gp108-probe" "$XB/build-rmd/gp108-rmd" "$KIT/prebuilt/"
cp -R "$ROOT/route-b/third_party/nv_rm_freebsd/." "$KIT/nvidia-470/"
# src/: pristine upstream with the port patch applied right here, then compared file for file with the build tree
cp -R "$ROOT/route-b/upstream" "$KIT/src"
rm -rf "$KIT/src/docs/images" "$KIT/src/.gitignore"
( cd "$KIT/src" && patch -p1 -s < "$ROOT/route-b/patches/$PATCHNAME" ) || { echo "the patch does not apply to route-b/upstream" >&2; exit 1; }
for f in gp108_rm_host.h macos_nv_os.c gp108_rmd.c; do
    cmp -s "$KIT/src/rm_macos/$f" "$XB/rm_macos/$f" || { echo "src after patching differs from the build tree: $f" >&2; exit 1; }
done
UNEXPECTED="$(diff -rq "$ROOT/route-b/upstream" "$KIT/src" \
    | grep -v -F "Only in $ROOT/route-b/upstream/docs: images" \
    | grep -v -F "Only in $ROOT/route-b/upstream: .gitignore" \
    | grep -v -E "^Files .*/rm_macos/(gp108_rm_host\.h|macos_nv_os\.c|gp108_rmd\.c) and .*/rm_macos/\1 differ$" || true)"
if [ -n "$UNEXPECTED" ]; then echo "src has files that are neither upstream nor the patch:" >&2; echo "$UNEXPECTED" >&2; exit 1; fi
cp "$ROOT/route-b/build/Makefile.rmd" "$KIT/build/"
cp "$ROOT/route-b/patches/$PATCHNAME" "$KIT/patches/"
cp "$ROOT/docs/findings.md" "$ROOT/docs/plan.md" "$ROOT/docs/results.md" "$KIT/docs/"

# checksums of the three prebuilt pieces, with where each one came from
{
    echo "prebuilt/GP108Bridge.kext   iyllyt/mx250-macos-driver release v1.1.0, NVIDIA-MX250-Driver-1.1.0.pkg"
    echo "                            (sha256 12d97f4cad911abeefc0046326919332df5982ab74fd816fdbb5d79145535437); its Info.plist is byte-identical to"
    echo "                            v2.0.0's kext/Info.plist and every log string and method name of v2.0.0's kext/GP108Bridge.cpp is in the binary."
    echo "                            Built by the author with Apple's tools and published as the driver of that release (the README"
    echo "                            names a MX250 on macOS 15.8.3 as the machine it was tested on). Not built or loaded by this project."
    echo "prebuilt/gp108-probe        v2.0.0 tools/gp108_probe.cpp, cross-compiled on Windows with Zig 0.17.1's clang and lld against the macOS 15.5 SDK."
    echo "prebuilt/gp108-rmd          v2.0.0 rm_macos/{elf64_rm_loader,macos_nv_os,gp108_rmd}.c plus $PATCHNAME, built the same way,"
    echo "                            linked with -pagezero_size 0x1000 as the loader requires."
    echo "                            None of the two has run on a Mac yet. bash run.sh --build replaces them with Apple-compiler builds."
    echo
    echo "sha256:"
    ( cd "$KIT" && sha256sum prebuilt/GP108Bridge.kext/Contents/MacOS/GP108Bridge prebuilt/GP108Bridge.kext/Contents/Info.plist \
        prebuilt/gp108-probe prebuilt/gp108-rmd nvidia-470/src/nvidia/nv-kernel.o )
} > "$KIT/prebuilt/ORIGIN.txt"

( cd "$KIT" && find . -type f ! -name SHA256SUMS.txt -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS.txt )
# nothing macOS may have left behind, and no Windows line endings in what the Mac will read
if find "$KIT" -name '._*' -o -name '.DS_Store' | grep -q .; then echo "metadata sidecar files in the kit" >&2; exit 1; fi
node "$ROOT/tools/bench/crcheck.js" "$KIT/run.sh" "$KIT/README.txt" "$KIT/build/Makefile.rmd" "$KIT/patches/$PATCHNAME" \
    "$KIT/prebuilt/ORIGIN.txt" "$KIT/SHA256SUMS.txt" "$KIT/src/Makefile" "$KIT/src/rm_macos/gp108_rmd.c" | grep -v 'CR=0 ' && { echo "carriage returns in the kit" >&2; exit 1; } || true
( cd "$KIT" && sha256sum -c --quiet SHA256SUMS.txt ) || { echo "SHA256SUMS.txt does not match the kit" >&2; exit 1; }

# Git Bash has no zip; its tar is GNU tar, which does not write zip archives; PowerShell's Compress-Archive writes
# backslashes in entry names. tools/make-zip.js writes the archive, tools/zipcheck.js reads it back.
ZIPNAME="gp1050-kit-$(date +%Y%m%d).zip"
rm -f "$ROOT/kit/$ZIPNAME"
node "$ROOT/tools/make-zip.js" "$KIT" "$ROOT/kit/$ZIPNAME" || { echo "writing the zip failed" >&2; exit 1; }
node "$ROOT/tools/zipcheck.js" "$ROOT/kit/$ZIPNAME" gp1050-kit/prebuilt/gp108-rmd gp1050-kit/run.sh gp1050-kit/README.txt \
    gp1050-kit/prebuilt/GP108Bridge.kext/Contents/MacOS/GP108Bridge gp1050-kit/nvidia-470/src/nvidia/nv-kernel.o \
    || { echo "the zip is not a usable zip archive" >&2; exit 1; }
echo "kit: $KIT  ($(find "$KIT" -type f | wc -l) files, $(du -sh "$KIT" | cut -f1))"
ls -l "$ROOT/kit/$ZIPNAME"
( cd "$ROOT/kit" && sha256sum "$ZIPNAME" )
