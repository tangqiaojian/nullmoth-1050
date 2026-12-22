#!/bin/bash
# usage: build.sh <path to an mx250-macos-driver checkout> [all|clean]
# Applies the GP107 patch when it is not in yet, then builds the RM host daemon and the client library.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
PATCH="$HERE/../patches/0001-query-the-chip-facts-instead-of-the-MX250-constants.patch"
NVFW="$HERE/../third_party/nv_rm_freebsd"

[ $# -ge 1 ] || { echo "usage: $0 <mx250-macos-driver checkout> [all|clean]" >&2; exit 2; }
REPO=$(cd "$1" && pwd)
[ -f "$REPO/rm_macos/gp108_rmd.c" ] || { echo "not a mx250-macos-driver checkout: $REPO" >&2; exit 2; }
[ -f "$NVFW/src/nvidia/nv-kernel.o" ] || { echo "missing $NVFW/src/nvidia/nv-kernel.o" >&2; exit 2; }

cd "$REPO"
if grep -q 'static void fill_hw_info' rm_macos/gp108_rmd.c; then
    echo "[build] patch already applied"
else
    patch -p1 < "$PATCH"
    echo "[build] patch applied"
fi

make -f "$HERE/Makefile.rmd" NVFW="$NVFW" "${2:-all}"
echo "[build] done: $REPO/build-rmd/"
