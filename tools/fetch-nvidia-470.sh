#!/bin/bash
# Puts back route-b/third_party/nv_rm_freebsd/, which is not in git: NVIDIA's FreeBSD driver package 470.256.02
# holds the two kernel binaries the kit loads, 43 MB of proprietary software that is not redistributed from here.
# Downloads the package from NVIDIA, checks it against the checksum recorded in route-b/README.md, unpacks it into a
# fresh temporary folder and copies out the files listed in route-b/third_party.manifest, checking each one. Nothing
# is written to the destination before every file has been found and checked.
#
#   bash tools/fetch-nvidia-470.sh [destination]        default: route-b/third_party/nv_rm_freebsd
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
URL="https://us.download.nvidia.com/XFree86/FreeBSD-x86_64/470.256.02/NVIDIA-FreeBSD-x86_64-470.256.02.tar.xz"
PKG_SHA=40d787fae82d653893b08afac4e0ec37a88f37154406bfb13d02bfc986881f5c
TOP="NVIDIA-FreeBSD-x86_64-470.256.02"
MANIFEST="$ROOT/route-b/third_party.manifest"
DEST="${1:-$ROOT/route-b/third_party/nv_rm_freebsd}"

have_cmd() { command -v "$1" >/dev/null 2>&1; }
sha256() { if have_cmd sha256sum; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }   # macOS has no sha256sum

[ -f "$MANIFEST" ] || { echo "missing: $MANIFEST" >&2; exit 1; }
have_cmd curl || { echo "curl is needed to download the package" >&2; exit 1; }
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT

echo "downloading $URL"
curl -fsSL --retry 3 -o "$W/package.tar.xz" "$URL"
[ "$(sha256 "$W/package.tar.xz")" = "$PKG_SHA" ] || { echo "the download is not the package recorded in route-b/README.md (sha256 differs); nothing was written" >&2; exit 1; }
mkdir "$W/x"
tar -xJf "$W/package.tar.xz" -C "$W/x"
[ -d "$W/x/$TOP" ] || { echo "the package does not unpack into $TOP/; nothing was written" >&2; exit 1; }

# check every file first, so a bad download leaves no half-filled destination behind
bad=0
while read -r sha src dst; do
    case "${sha:-}" in ''|'#'*) continue ;; esac
    if [ ! -f "$W/x/$TOP/$src" ]; then echo "not in the package: $src" >&2; bad=1
    elif [ "$(sha256 "$W/x/$TOP/$src")" != "$sha" ]; then echo "not the file the manifest recorded: $src" >&2; bad=1; fi
done < "$MANIFEST"
[ "$bad" = 0 ] || { echo "nothing was written to $DEST" >&2; exit 1; }

while read -r sha src dst; do
    case "${sha:-}" in ''|'#'*) continue ;; esac
    mkdir -p "$DEST/$(dirname "$dst")"
    cp "$W/x/$TOP/$src" "$DEST/$dst"
    [ "$(sha256 "$DEST/$dst")" = "$sha" ] || { echo "copied file does not match: $dst" >&2; exit 1; }
done < "$MANIFEST"
echo "done: $(grep -c -v '^#' "$MANIFEST") files in $DEST, each checked against $MANIFEST"
