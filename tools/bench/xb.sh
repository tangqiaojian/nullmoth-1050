#!/bin/bash
# Cross-build of the mx250 sources for macOS x86_64 on Windows, with Zig's clang and lld and the macOS 15.5 SDK.
# Setup: tools/bench/setup.sh.  Usage: xb.sh <kextobj|probe|rmd|all> <source-dir>
#   <source-dir> is a tree in the upstream Makefile layout. Nothing here runs on a GPU; the point is that the sources
#   and the port patch compile without diagnostics against the SDK the Makefile targets, and that the two userland
#   programs link with exactly the libraries Makefile.rmd names. The kext can only be compiled to an object: making a
#   kext bundle takes Apple's linker.
#
#   Apple's clang and stock clang differ in what they accept from the SDK headers, so this bench works around two
#   places in its private copy of the SDK (setup.sh does it): the include order for os/base.h, and the CF_ENUM macros.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ZIG=/tmp/zig/zig-x86_64-windows-0.17.1/zig.exe
SDK="$(cygpath -m /tmp)/osxsdk/MacOSX15.5.sdk"     # where setup.sh unpacks the SDK
TMPW="$(cygpath -m /tmp)"
SRC=${2:?source dir}
NVFW="$(cd "$HERE/../../route-b/third_party/nv_rm_freebsd" && pwd)"   # tools/fetch-nvidia-470.sh puts it back
cd "$SRC" || exit 2
mkdir -p build build-rmd

KH="$SDK/System/Library/Frameworks/Kernel.framework/Headers"
COMMON=(-target x86_64-macos -nostdinc -fno-sanitize=all)
USR=(-isystem "$SDK/usr/include" -isystem "$SDK/usr/include/c++/v1")
FWS=(-F "$SDK/System/Library/Frameworks")
FRAMEWORKS=(-framework IOKit -framework CoreFoundation -framework IOSurface)
NVINC=(-I "$NVFW/src/nvidia" -I "$NVFW/src/common/inc" -I "$NVFW/src/nvidia-modeset")

filt() {
  sed -e "s#$KH#KERNEL:#g" -e "s#$SDK#SDK:#g" \
      -e 's#.*zig-x86_64-windows-0.17.1.lib.#ZIG:#g' -e 's#.*zig-x86_64-windows-0.17.1\\lib\\#ZIG:#g' \
      -e "s#$SRC/##g" -e "s#$TMPW/##g"
}
run() { "$@" 2>&1 | filt; return "${PIPESTATUS[0]}"; }

kextobj() {
  echo "== kext object (upstream KEXT_CXXFLAGS)"
  run "$ZIG" c++ "${COMMON[@]}" -std=gnu++17 -isystem "$KH" "${USR[@]}" -Iinclude -mkernel -fno-builtin -fno-common \
     -fno-exceptions -fno-rtti -fno-stack-protector -DKERNEL -DKERNEL_PRIVATE -DDRIVER_PRIVATE -DAPPLE -DNeXT \
     -Wall -Wextra -Werror -Wno-deprecated-declarations -O2 -c kext/GP108Bridge.cpp -o build/GP108Bridge.o
  echo "   exit: $?"
}

probe() {
  echo "== probe (upstream USER_CXXFLAGS / USER_LDFLAGS)"
  run "$ZIG" c++ "${COMMON[@]}" -std=c++17 "${USR[@]}" "${FWS[@]}" -Iinclude -Wall -Wextra -Werror -O2 \
     -c tools/gp108_probe.cpp -o build/gp108_probe.o
  echo "   object exit: $?"
  # Zig's own libc++ cannot be built here, so the SDK's stub of the system libc++ is passed as a file instead of -lc++.
  run "$ZIG" cc "${COMMON[@]}" "${FWS[@]}" -L "$SDK/usr/lib" build/gp108_probe.o "$SDK/usr/lib/libc++.tbd" "${FRAMEWORKS[@]}" \
     -o build/gp108-probe
  echo "   link exit: $?"
}

rmd() {
  local f rc=0
  echo "== daemon objects (Makefile.rmd CFLAGS)"
  for f in elf64_rm_loader macos_nv_os gp108_rmd gp108_nvk_bridge_rm rm_boot_test; do
    [ -f "rm_macos/$f.c" ] || { echo "   (no rm_macos/$f.c)"; continue; }
    run "$ZIG" cc "${COMMON[@]}" -std=gnu11 "${USR[@]}" "${FWS[@]}" -O2 -g -Wall -Wextra \
       -Iinclude -Irm_macos -Irm_macos/sdk_inc "${NVINC[@]}" -c "rm_macos/$f.c" -o "build-rmd/$f.o"
    r=$?; [ $r -eq 0 ] || rc=$r
    echo "   rm_macos/$f.c exit: $r"
  done
  echo "== daemon link (Makefile.rmd LDFLAGS and LIBS; Apple's -no_pie is not a clang option here)"
  run "$ZIG" cc "${COMMON[@]}" "${FWS[@]}" -L "$SDK/usr/lib" build-rmd/elf64_rm_loader.o build-rmd/macos_nv_os.o build-rmd/gp108_rmd.o \
     "${FRAMEWORKS[@]}" -lpthread -lm -Wl,-pagezero_size,0x1000 -o build-rmd/gp108-rmd
  r=$?; [ $r -eq 0 ] || rc=$r
  echo "   link exit: $r"
  [ $rc -eq 0 ] && ls -l build-rmd/gp108-rmd
  return $rc
}

case "${1:-all}" in
  kextobj) kextobj ;;
  probe)   probe ;;
  rmd)     rmd ;;
  all)     kextobj && probe && rmd ;;
  *) echo "unknown target $1"; exit 2 ;;
esac
