#!/bin/bash
# Regression run for kit-src/run.sh on Windows, with stand-ins for the macOS tools. Usage: bash tools/bench/runsh-test/run.sh
#
# The stand-ins model how PlistBuddy, plutil, diskutil, the probe and the daemon are believed to behave. They prove the
# script's own flow, quoting, counting and read-back checks. They cannot prove those models.
#
# scenarios with config.plist:        base (PlistBuddy appends), refuse (it refuses -> plutil path), rerun (on an edited
#                                    config), clean (no dGPU SSDT, no -wegnoegpu), rerun2 (refuse, on an edited config),
#                                    empty (Kernel -> Add empty), onlyflag (boot-args is just -wegnoegpu)
# scenarios with the whole script:   A --test, kext not loaded        B no OpenCore EFI partition
#                                    C kext loaded: tests + daemon    C2 --test --no-t1: T0 only
#                                    D deploy (answers y)
#                                    G deploy again (answers n)       E --restore
#                                    F decline (answers n)            H after reboot: tests + daemon
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
T=/tmp/kittest
XB=/tmp/xbuild/patched
fails=0

pass() { printf 'PASS  %s\n' "$1"; }
flunk() { printf 'FAIL  %s: %s\n' "$1" "$2"; fails=$((fails + 1)); }

# ---------------------------------------------------------------- stand-ins
rm -rf "$T"; mkdir -p "$T/bin" "$T/shim" "$T/cfg" "$T/home" "$T/manual"
cp "$HERE/pbtool.js" "$T/bin/pbtool.js"; cp "$HERE/verify.js" "$T/verify.js"; cp "$HERE/cfg/make.js" "$T/cfg/make.js"
KTW="$(cygpath -m "$T")"
printf '#!/bin/bash\nexec node "%s/bin/pbtool.js" pb "$@"\n' "$KTW" > "$T/bin/PlistBuddy"
printf '#!/bin/bash\nexec node "%s/bin/pbtool.js" plutil "$@"\n' "$KTW" > "$T/bin/plutil"
chmod +x "$T/bin/PlistBuddy" "$T/bin/plutil"
node "$T/cfg/make.js" >/dev/null || { echo "could not write the sample configs"; exit 1; }

mk() { printf '%s\n' "$2" > "$T/shim/$1"; chmod +x "$T/shim/$1"; }
mk uname '#!/bin/bash
case "$1" in -s) echo Darwin;; -m) echo x86_64;; -r) echo 23.6.0;; *) /usr/bin/uname "$@";; esac'
mk xattr '#!/bin/bash
exit 0'
mk cp '#!/bin/bash
# macOS cp takes -X (leave extended attributes behind); the cp of Git Bash does not know that option
args=()
for a in "$@"; do
    if [ "$a" = -RX ]; then args+=(-R); else args+=("$a"); fi
done
exec /usr/bin/cp "${args[@]}"'
for c in ioreg csrutil nvram kmutil sw_vers log; do mk $c '#!/bin/bash
exit 0'; done
mk sudo '#!/bin/bash
case "${1:-}" in -v|-n) exit 0;; esac
exec "$@"'
mk diskutil '#!/bin/bash
# disk0s1 is an EFI partition; its contents live in /tmp/kittest/dstate/esp
S=/tmp/kittest/dstate
case "$1" in
  list) printf "/dev/disk0 (internal, physical):\n   #:                       TYPE NAME                    SIZE       IDENTIFIER\n   0:      GUID_partition_scheme                        *500.1 GB   disk0\n   1:                        EFI EFI                     314.6 MB   disk0s1\n   2:                 Apple_APFS Container disk2            499.8 GB   disk0s2\n";;
  info) case "$2" in
          disk0s1) if [ -f $S/mnt ]; then printf "   Device Identifier:        disk0s1\n   Device / Media Name:       EFI system partition\n   Mount Point:               %s\n" "$(cat $S/mnt)";
                   else printf "   Device Identifier:        disk0s1\n   Device / Media Name:       EFI system partition\n   Mount Point:               Not mounted (no file system)\n"; fi;;
          /) printf "   Part of Whole:            disk0s2\n   APFS Physical Store:      disk0s2\n";;
          *) exit 1;; esac;;
  mount) if [ -f $S/mnt ]; then exit 0; fi; mkdir -p $S/m; cp -R $S/esp/EFI $S/m/; echo $S/m > $S/mnt;;
  unmount) if [ -f $S/mnt ]; then rm -rf $S/esp/EFI; cp -R $S/m/EFI $S/esp/; rm -rf $S/m $S/mnt; fi;;
  *) exit 0;;
esac'

# a stand-in kit: the real run.sh, dummy kext and nv-kernel.o, stand-in probe and daemon
K="$T/kit"
mkdir -p "$K/prebuilt/GP108Bridge.kext/Contents/MacOS" "$K/nvidia-470/src/nvidia"
cp "$ROOT/kit-src/run.sh" "$K/run.sh"
echo x > "$K/prebuilt/GP108Bridge.kext/Contents/Info.plist"; echo x > "$K/prebuilt/GP108Bridge.kext/Contents/MacOS/GP108Bridge"
echo x > "$K/nvidia-470/src/nvidia/nv-kernel.o"
cat > "$K/prebuilt/gp108-probe" <<'EOF'
#!/bin/bash
if [ "${KEXT_LOADED:-0}" != 1 ]; then
  echo "[gp108-probe] GP108Bridge.kext service not found in IORegistry."
  exit 1
fi
case " $* " in *" --power-on "*) echo "[gp108-probe] Requesting ACPI _ON power-up..."; echo "              PowerOn result: 0x0";; esac
case " $* " in *" --power-off "*) echo "[gp108-probe] Requesting ACPI _OFF power-down (D3cold)..."; echo "              PowerOff result: 0x0"; exit 0;; esac
cat <<'P'
============================================================
 NVIDIA GP108 (MX250) Hardware Bridge Status
============================================================
  PCI ID         : 10de:1c8d (Subsys 1028:087c, Rev 0xa1)
  ACPI Path      : IOACPIPlane:/_SB/PCI0@0/PEG0@1/PXSX@0
  Power State    : D0 (Powered ON)
  PMC_BOOT_0     : 0x13700a1 -> GP107 (Pascal)
  VRAM Strap     : 4096 MB
  VBIOS          : 65536 bytes (Source: ACPI _ROM)
  [VBIOS] Saved 65536 bytes to hw/mx250_vbios.rom
=== [1] Userspace BAR0 MMIO & Hardware Timer Verification ===
  [PASS] Mapped BAR0 @ 0x110000000
  [PASS] GPU PTIMER 10ms delta = 10012345 ns
=== [2] 40-bit Pascal DMA Buffer Allocation & Userspace Mapping ===
  [PASS] Allocated 64KB DMA slot=0
=== [3] IOSurface Zero-Copy Physical Page Pinning (Phase 4 PRIME Preview) ===
  [PASS] Pinned 1920x1080 IOSurface
P
EOF
cat > "$K/prebuilt/gp108-rmd" <<'EOF'
#!/bin/bash
echo "[gp108-rm] Loading ELF $1"
echo "[gp108-rmd] chip: PMC_BOOT_0 0x13700a1 -> GP107 (chipset 0x137), GPC mask 0x7 -> 3 GPC, 5 TPC (SMs per TPC 2), VRAM 4096 MB"
echo "[gp108-rmd] Ready on /tmp/gp108_rmd.sock — Full-Blood P0 Active (GPCCLK=1493.0 MHz, MCLK=3504.0 MHz)"
sleep 2
echo "[gp108-rmd] Clean shutdown complete."
EOF
chmod +x "$K/prebuilt/gp108-probe" "$K/prebuilt/gp108-rmd"

export PATH="$T/shim:$T/bin:$PATH"
export GP1050_PLISTBUDDY="$T/bin/PlistBuddy" KT="$T" KTW="$KTW"

# ---------------------------------------------------------------- config.plist scenarios
cat > "$T/t.sh" <<'EOF'
#!/bin/bash
set -u
SRC="${1:?source config}"
set --
. <(sed '/^# -\+ main/,$d' "$RUNSH")
PB="$GP1050_PLISTBUDDY"
REPORT="/tmp/kittest/out-$SCEN"; rm -rf "$REPORT"; mkdir -p "$REPORT"; LOG="$REPORT/run.log"
prepare_config "$SRC"
EOF
# verify.js takes its locations from KT / KTW / GP1050_PLISTBUDDY in the environment
export RUNSH="$ROOT/kit-src/run.sh"

for S in base refuse rerun clean rerun2 empty onlyflag; do
    unset MOCK_PB_ADD_REFUSE
    case $S in
        base)     SRC="$T/cfg/base.plist" ;;
        refuse)   SRC="$T/cfg/base.plist"; export MOCK_PB_ADD_REFUSE=1 ;;
        rerun)    SRC="$T/out-base/config.plist" ;;
        clean)    SRC="$T/cfg/clean.plist" ;;
        rerun2)   SRC="$T/out-refuse/config.plist"; export MOCK_PB_ADD_REFUSE=1 ;;
        empty)    SRC="$T/cfg/empty.plist" ;;
        onlyflag) SRC="$T/cfg/onlyflag.plist" ;;
    esac
    SCEN=$S bash "$T/t.sh" "$SRC" > "$T/out-$S.console" 2>&1; rc=$?
    [ $rc -eq 0 ] || { flunk "config/$S" "prepare_config exit $rc: $(grep -m1 '停下了' "$T/out-$S.console")"; continue; }
    if [ $S = onlyflag ]; then
        grep -q "boot-args：'-wegnoegpu' -> ''" "$T/out-$S.console" && ! grep -q wegnoegpu "$T/out-$S/config.plist" \
            && pass "config/$S (boot-args key removed)" || flunk "config/$S" "$(tail -3 "$T/out-$S.console" | tr '\n' ' ')"
    else
        out="$(node "$T/verify.js" $S 2>&1 | head -6 | tr '\n' ' ')"
        case "$out" in *": PASS"*) pass "config/$S${out#*: PASS}";; *) flunk "config/$S" "$out";; esac
    fi
done

# ---------------------------------------------------------------- whole-script scenarios
flow() {   # flow <name> <expected exit> <answers on stdin> <KEXT_LOADED> <args...>; prints nothing, the caller reports
    local name="$1" want="$2" input="$3" loaded="$4"; shift 4
    ( cd "$K" && printf '%s\n' "$input" | KEXT_LOADED="$loaded" HOME="$T/home" bash run.sh "$@" > "$T/flow-$name.txt" 2>&1; echo $? > "$T/flow-$name.rc" )
    [ "$(cat "$T/flow-$name.rc")" = "$want" ]
}
esp_reset() { rm -rf "$T/dstate"; mkdir -p "$T/dstate/esp/EFI/OC/Kexts"; cp "$T/cfg/base.plist" "$T/dstate/esp/EFI/OC/config.plist"; cp "$T/cfg/base.plist" "$T/orig.plist"; rm -rf "$T/home"; mkdir -p "$T/home"; }

esp_reset
flow "A --test, kext not loaded" 1 "" 0 --test && grep -q '先运行 bash run.sh' "$T/flow-A --test, kext not loaded.txt" && pass "A --test, kext not loaded" || flunk "A" "$(tail -2 "$T/flow-A --test, kext not loaded.txt" | tr '\n' ' ')"
rm -rf "$T/dstate"; mkdir -p "$T/dstate"     # an EFI partition without OpenCore
flow "B no OpenCore ESP" 1 "" 0 && grep -q '找不到带 OpenCore 的 EFI 分区' "$T/flow-B no OpenCore ESP.txt" && pass "B no OpenCore ESP" || flunk "B" "$(tail -2 "$T/flow-B no OpenCore ESP.txt" | tr '\n' ' ')"
esp_reset
flow "C tests + daemon" 0 "" 1 \
 && grep -q 'T0 通过' "$T/flow-C tests + daemon.txt" && grep -q '\[gp108-rmd\] Ready on' "$T/flow-C tests + daemon.txt" \
 && grep -q 'chip: PMC_BOOT_0 0x13700a1 -> GP107' "$T/flow-C tests + daemon.txt" && [ -s "$T"/kit/report-*/SUMMARY.txt ] \
 && pass "C tests + daemon" || flunk "C" "$(grep -E 'T0|停下了|没有留下' "$T/flow-C tests + daemon.txt" | tr '\n' ' ')"
flow "C2 T0 only" 0 "" 1 --test --no-t1 && grep -q 'T0 通过' "$T/flow-C2 T0 only.txt" && grep -q -- '--no-t1 的要求' "$T/flow-C2 T0 only.txt" \
 && ! grep -q '=== T1' "$T/flow-C2 T0 only.txt" && pass "C2 --test --no-t1 (T0 only, the RM is not started)" \
 || flunk "C2 T0 only" "$(grep -E 'T0|T1|停下了|no-t1' "$T/flow-C2 T0 only.txt" | tr '\n' ' ')"
esp_reset
flow "D deploy" 0 "y" 0 || flunk "D" "$(tail -3 "$T/flow-D deploy.txt" | tr '\n' ' ')"
E=$T/dstate/esp/EFI/OC
if [ -f "$E/Kexts/GP108Bridge.kext/Contents/MacOS/GP108Bridge" ] && cmp -s "$T/orig.plist" "$E/config.gp1050-backup.plist" \
   && [ "$(find "$E/Kexts/GP108Bridge.kext" -type f | wc -l)" = 2 ] && ls "$T"/home/gp1050-backup-*/EFI/OC/config.plist >/dev/null 2>&1; then
    mkdir -p "$T/out-deploy"; cp "$E/config.plist" "$T/out-deploy/config.plist"
    out="$(node "$T/verify.js" deploy 2>&1 | head -4 | tr '\n' ' ')"; case "$out" in *": PASS"*) pass "D deploy (${out#*: PASS}); backup on the ESP and in the home folder";; *) flunk "D deploy" "deployed config: $out";; esac
else flunk "D deploy" "files on the ESP: $(find "$E" -type f | tr '\n' ' ')"; fi
flow "D2 deploy again, answers y" 0 "y" 0
if cmp -s "$T/orig.plist" "$E/config.gp1050-backup.plist" && [ "$(ls -d "$T"/home/gp1050-backup-* 2>/dev/null | wc -l)" = 2 ] \
   && grep -q '保留不动' "$T/flow-D2 deploy again, answers y.txt"; then
    pass "D2 deploy again (the original on the ESP is kept, a second home backup is made)"
else flunk "D2 deploy again" "$(grep -E '停下了|保留|backup' "$T/flow-D2 deploy again, answers y.txt" | tr '\n' ' '); backups: $(ls -d "$T"/home/gp1050-backup-* 2>/dev/null | wc -l)"; fi
cp "$E/config.plist" "$T/deployed.plist"
flow "G deploy again, decline" 1 "n" 0 && cmp -s "$T/deployed.plist" "$E/config.plist" && grep -q '原有 4 项一条没动' "$T/flow-G deploy again, decline.txt" \
   && pass "G deploy again, decline (ESP untouched)" || flunk "G" "$(grep -E '停下了|Kernel -> Add' "$T/flow-G deploy again, decline.txt" | tr '\n' ' ')"
flow "H after reboot" 0 "" 1 && grep -q 'T0 通过' "$T/flow-H after reboot.txt" && pass "H after reboot" || flunk "H" "$(grep -E 'T0|停下了' "$T/flow-H after reboot.txt" | tr '\n' ' ')"
flow "E --restore" 0 "" 0 --restore && cmp -s "$T/orig.plist" "$E/config.plist" && [ ! -e "$E/Kexts/GP108Bridge.kext" ] \
   && pass "E --restore (back to the original after two deploys)" || flunk "E --restore" "$(tail -2 "$T/flow-E --restore.txt" | tr '\n' ' ')"
rm -f "$E/config.gp1050-backup.plist"     # no copy on the ESP: the oldest backup in the home folder is used
flow "E2 --restore without the copy on the ESP" 0 "" 0 --restore && cmp -s "$T/orig.plist" "$E/config.plist" && grep -q '用最早的备份' "$T/flow-E2 --restore without the copy on the ESP.txt" \
   && pass "E2 --restore without the copy on the ESP" || flunk "E2" "$(tail -2 "$T/flow-E2 --restore without the copy on the ESP.txt" | tr '\n' ' ')"
esp_reset
flow "F decline" 1 "n" 0 && cmp -s "$T/orig.plist" "$E/config.plist" && [ ! -e "$E/Kexts/GP108Bridge.kext" ] && [ ! -e "$E/config.gp1050-backup.plist" ] \
   && pass "F decline (nothing written)" || flunk "F decline" "$(find "$E" -type f | tr '\n' ' ')"

echo
[ $fails -eq 0 ] && echo "all scenarios passed" || echo "$fails scenario(s) failed"
exit $fails
