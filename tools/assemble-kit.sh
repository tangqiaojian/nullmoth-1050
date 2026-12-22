#!/bin/bash
# Builds a kit folder out of this repository, for a Mac that cloned it from GitHub. The result has the layout of the kit
# the Windows side cross-builds (tools/make-kit.sh), without the two programs cross-built there: on the Mac they are
# compiled in place with   bash <kit>/run.sh --build   (needs the Xcode Command Line Tools), which also compiles the
# kext from source in place of the author's prebuilt one.
#
#   bash tools/assemble-kit.sh [destination]        default: kit/gp1050-kit inside this repository
# Run bash tools/fetch-nvidia-470.sh first: NVIDIA's files are not in git.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UPSTREAM="$ROOT/route-b/upstream"
PATCH="$ROOT/route-b/patches/0001-query-the-chip-facts-instead-of-the-MX250-constants.patch"
NV="$ROOT/route-b/third_party/nv_rm_freebsd"
KEXT="$ROOT/prebuilt-upstream/GP108Bridge.kext"
DEST="${1:-$ROOT/kit/gp1050-kit}"
have_cmd() { command -v "$1" >/dev/null 2>&1; }

[ -f "$NV/src/nvidia/nv-kernel.o" ] || { echo "missing: $NV/src/nvidia/nv-kernel.o   (run bash tools/fetch-nvidia-470.sh first)" >&2; exit 1; }
for f in "$PATCH" "$KEXT/Contents/MacOS/GP108Bridge" "$KEXT/Contents/Info.plist" "$ROOT/route-b/build/Makefile.rmd" \
         "$ROOT/kit-src/run.sh" "$ROOT/kit-src/README.txt" "$UPSTREAM/rm_macos/gp108_rmd.c" \
         "$ROOT/route-b/patched/rm_macos/gp108_rm_host.h" "$ROOT/route-b/patched/rm_macos/macos_nv_os.c" \
         "$ROOT/route-b/patched/rm_macos/gp108_rmd.c" "$ROOT/docs/findings.md" "$ROOT/docs/plan.md" "$ROOT/docs/results.md"; do
    [ -f "$f" ] || { echo "missing: $f" >&2; exit 1; }
done
have_cmd patch || { echo "patch is needed to apply the port patch" >&2; exit 1; }
have_cmd cmp || { echo "cmp is needed to check the result" >&2; exit 1; }

# the destination is replaced, so it must be a kit folder: new, or one made by this script or by tools/make-kit.sh
case "$DEST" in
    ""|/|"$ROOT"|"$HOME"|"$ROOT"/route-b*|"$ROOT"/tools*|"$ROOT"/kit-src*|"$ROOT"/prebuilt-upstream*|"$ROOT"/docs*|"$ROOT"/handoff-src*)
        echo "refusing to replace $DEST" >&2; exit 1 ;;
esac
if [ -e "$DEST" ] && [ ! -f "$DEST/run.sh" ]; then echo "$DEST exists and is not a kit folder; nothing was written" >&2; exit 1; fi

rm -rf "$DEST"
mkdir -p "$DEST/prebuilt" "$DEST/build" "$DEST/patches" "$DEST/docs"
cp "$ROOT/kit-src/run.sh" "$ROOT/kit-src/README.txt" "$DEST/"
cp -R "$KEXT" "$DEST/prebuilt/GP108Bridge.kext"
cp -R "$NV" "$DEST/nvidia-470"
cp "$ROOT/route-b/build/Makefile.rmd" "$DEST/build/"
cp "$PATCH" "$DEST/patches/"
cp "$ROOT/docs/findings.md" "$ROOT/docs/plan.md" "$ROOT/docs/results.md" "$DEST/docs/"

# src/: the upstream snapshot without its documentation pictures, with the port patch applied
cp -R "$UPSTREAM" "$DEST/src"
rm -rf "$DEST/src/docs/images" "$DEST/src/.gitignore"
( cd "$DEST/src" && patch -p1 -s < "$PATCH" ) || { echo "the port patch did not apply; nothing usable was built in $DEST" >&2; exit 1; }
for f in gp108_rm_host.h macos_nv_os.c gp108_rmd.c; do
    cmp -s "$DEST/src/rm_macos/$f" "$ROOT/route-b/patched/rm_macos/$f" \
        || { echo "the patched src/rm_macos/$f is not what route-b/patched holds; nothing usable was built in $DEST" >&2; exit 1; }
done

echo "kit: $DEST"
echo "it has no gp108-probe and no gp108-rmd yet; on the Mac, compile them (and the kext) with:"
echo "    bash $DEST/run.sh --build"
