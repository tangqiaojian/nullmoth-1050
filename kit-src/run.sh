#!/bin/bash
# GTX 1050 (GP107) bridge kit for a Dell G3 on macOS 15: one command.
#
#   bash run.sh             check this Mac, put the bridge kext into OpenCore (asks first, backs the EFI up); after a
#                           reboot run it again: it then runs the tests and puts a report zip on the Desktop
#   bash run.sh --test      only run the tests; the EFI is not touched
#   bash run.sh --no-t1     stop after the bridge tests (T0); the NVIDIA RM is not started. May be combined with --test
#   bash run.sh --restore   undo the OpenCore change: kext out, config.plist back to the original kept on the EFI
#                           partition by the first deploy, else the oldest backup in the home folder
#   bash run.sh --build     compile the kext and the tools on this Mac (Xcode Command Line Tools) and use those instead
#
# Written and compile-checked on a Windows machine; nothing in this file has run on a Mac yet. Every step that changes
# the machine edits a copy first and reads the result back before it counts as done. Only programs that ship with
# macOS are used: diskutil, PlistBuddy, plutil, ioreg, log, zip.

set -u

KIT="$(cd "$(dirname "$0")" && pwd)"
TS="$(date +%Y%m%d-%H%M%S)"
REPORT="$KIT/report-$TS"
LOG="$REPORT/run.log"
PREBUILT="$KIT/prebuilt"
NVKERNEL="$KIT/nvidia-470/src/nvidia/nv-kernel.o"
PB="${GP1050_PLISTBUDDY:-/usr/libexec/PlistBuddy}"   # the override exists for the test bench on Windows only
MODE=full
NO_T1=0          # --no-t1: T1 is the first real initialisation of the card and can hang the machine
NVRAM_GUID="7C436110-AB2A-4BBB-A880-FE41995C9F82"
OC_PART=""
OC_MNT=""
BACKUP=""
C=""

KEXT_ENTRY_JSON='{"Arch":"x86_64","BundlePath":"GP108Bridge.kext","Comment":"NVIDIA GTX 1050 bridge (gp1050-kit)","Enabled":true,"ExecutablePath":"Contents/MacOS/GP108Bridge","MaxKernel":"","MinKernel":"","PlistPath":"Contents/Info.plist"}'

for a in "$@"; do
    case "$a" in
        --test)    MODE=test ;;
        --no-t1)   NO_T1=1 ;;
        --restore) MODE=restore ;;
        --build)   MODE=build ;;
        *) echo "unknown option: $a (use --test, --no-t1, --restore or --build)"; exit 2 ;;
    esac
done

mkdir -p "$REPORT"

say() { printf '%s\n' "$*" | tee -a "$LOG"; }
die() { say ""; say "停下了：$*"; say "没有改动别的。把这段话和这个文件带回来：$LOG"; exit 1; }
ask() {  # ask "<question>" -> exit status 0 for yes
    local ans=""
    printf '%s [y/N] ' "$1"
    read -r ans
    [ "$ans" = "y" ] || [ "$ans" = "Y" ]
}
have_cmd() { command -v "$1" >/dev/null 2>&1; }

# ---------------------------------------------------------------- the OpenCore EFI partition

esp_partitions() {   # every EFI system partition, as diskXsY
    diskutil list 2>/dev/null | sed -n 's/^ *[0-9][0-9]*:[[:space:]]*EFI[[:space:]].*[[:space:]]\(disk[0-9][0-9]*s[0-9][0-9]*\)[[:space:]]*$/\1/p'
}
# An unmounted volume answers "Mount Point:  Not mounted (no file system)", so that line is not a path.
mount_point_of() { diskutil info "$1" 2>/dev/null | sed -n 's/^[[:space:]]*Mount Point:[[:space:]]*//p' | head -1 | grep -v -i '^Not mounted'; }

# sets OC_PART: the EFI partition that holds EFI/OC/config.plist
find_oc_esp() {
    local cands="" p m mine n c bootdisk pick
    for p in $(esp_partitions); do
        m="$(mount_point_of "$p")"; mine=0
        if [ -z "$m" ]; then
            diskutil mount readOnly "$p" >/dev/null 2>&1; m="$(mount_point_of "$p")"; mine=1
        fi
        if [ -n "$m" ] && [ -f "$m/EFI/OC/config.plist" ]; then cands="$cands $p"; fi
        if [ "$mine" = 1 ]; then diskutil unmount "$p" >/dev/null 2>&1; fi
    done
    [ -n "$cands" ] || return 1
    n=0; for c in $cands; do n=$((n + 1)); done
    if [ "$n" -gt 1 ]; then
        # prefer the EFI partition on the disk macOS was started from
        bootdisk="$(diskutil info / 2>/dev/null | sed -n 's/^[[:space:]]*APFS Physical Store:[[:space:]]*//p' | head -1 | sed 's/s[0-9][0-9]*$//')"
        [ -n "$bootdisk" ] || bootdisk="$(diskutil info / 2>/dev/null | sed -n 's/^[[:space:]]*Part of Whole:[[:space:]]*//p' | head -1)"
        pick=""
        for c in $cands; do
            if [ "$(printf '%s' "$c" | sed 's/s[0-9][0-9]*$//')" = "$bootdisk" ]; then pick="$pick $c"; fi
        done
        [ -n "$pick" ] && cands="$pick"
        n=0; for c in $cands; do n=$((n + 1)); done
        if [ "$n" -gt 1 ]; then
            say "找到了 $n 个带 OpenCore 的 EFI 分区，不知道该用哪一个："
            for c in $cands; do say "    $c   $(diskutil info "$c" 2>/dev/null | sed -n 's/^[[:space:]]*Device \/ Media Name:[[:space:]]*//p' | head -1)"; done
            die "先别动。把这几行带回来，或者只让要用的那一个分区保持接在机器上。"
        fi
    fi
    for c in $cands; do OC_PART="$c"; done
    return 0
}

mount_esp_rw() {
    local m
    m="$(mount_point_of "$OC_PART")"
    if [ -n "$m" ]; then sudo diskutil unmount "$OC_PART" >/dev/null 2>&1; fi   # it may be mounted read-only
    sudo diskutil mount "$OC_PART" >/dev/null 2>&1
    OC_MNT="$(mount_point_of "$OC_PART")"
    [ -n "$OC_MNT" ] && [ -d "$OC_MNT/EFI/OC" ]
}
unmount_esp() { sudo diskutil unmount "$OC_PART" >/dev/null 2>&1; }

# ---------------------------------------------------------------- config.plist, on a copy

pb()     { "$PB" -c "$1" "$C" 2>>"$LOG"; }                 # edit; the caller checks the exit status
pbget()  { "$PB" -c "Print :$1" "$C" 2>/dev/null; }        # read one value
pbdicts() { "$PB" -c "Print :$1" "$C" 2>/dev/null | grep -c -E '^[[:space:]]*Dict[[:space:]]*(=)?[[:space:]]*\{'; }   # array length
pljson() { plutil -extract "$1" json -o - "$C" 2>/dev/null; }

is_dgpu_off_path() {   # an SSDT that switches the discrete GPU off
    local lp; lp="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
    case "$lp" in *nohyb*|*no-hyb*) return 0 ;; esac
    case "$lp" in
        *dgpu*|*d-gpu*|*dgfx*|*nvidia*|*nv-gpu*|*discrete*)
            case "$lp" in *off*|*disable*|*down*|*power*|*sleep*) return 0 ;; esac ;;
    esac
    return 1
}

add_kext_entry() {   # one Kernel -> Add entry for GP108Bridge.kext; old ones from a previous run are dropped first
    local n nj before="" after="" i v total
    n="$(pbdicts 'Kernel:Add')"
    if [ "$n" -eq 0 ] 2>/dev/null; then     # no entries at all, or a listing that does not look like the assumed one
        if [ "$(pljson Kernel.Add | tr -d '[:space:]')" != "[]" ]; then die "config.plist 里读不到 Kernel -> Add 的条目，没有部署。"; fi
    elif [ "$n" -gt 0 ] 2>/dev/null; then :; else die "config.plist 里读不到 Kernel -> Add 的条目（读到 '$n'）。"; fi
    nj="$(pljson Kernel.Add | grep -c '"BundlePath"')"
    if [ "$nj" -gt 0 ] 2>/dev/null && [ "$nj" != "$n" ]; then die "两种方法数出来的 Kernel -> Add 条目数不一样（$n 和 $nj），没有部署。"; fi
    say "  Kernel -> Add 现有 $n 项"
    i=0
    while [ "$i" -lt "$n" ]; do
        v="$(pbget "Kernel:Add:$i:BundlePath")"
        if [ "$v" = "GP108Bridge.kext" ]; then
            say "  去掉上次加的那一项（第 $i 项）"
            pb "Delete :Kernel:Add:$i" || die "PlistBuddy 删不掉旧的 Kernel -> Add 项。"
            n=$((n - 1))
        else
            before="$before
$v"
            i=$((i + 1))
        fi
    done

    # Append. PlistBuddy takes the new index explicitly; if that is refused, the whole array is replaced through plutil
    # with its own JSON of the existing entries plus the new one.
    if pb "Add :Kernel:Add:$n dict"; then
        plutil -insert "Kernel.Add.$n.Arch"           -string "x86_64"                             "$C" >>"$LOG" 2>&1 || die "写 Arch 失败。"
        plutil -insert "Kernel.Add.$n.BundlePath"     -string "GP108Bridge.kext"                   "$C" >>"$LOG" 2>&1 || die "写 BundlePath 失败。"
        plutil -insert "Kernel.Add.$n.Comment"        -string "NVIDIA GTX 1050 bridge (gp1050-kit)" "$C" >>"$LOG" 2>&1 || die "写 Comment 失败。"
        plutil -insert "Kernel.Add.$n.Enabled"        -bool   true                                "$C" >>"$LOG" 2>&1 || die "写 Enabled 失败。"
        plutil -insert "Kernel.Add.$n.ExecutablePath" -string "Contents/MacOS/GP108Bridge"           "$C" >>"$LOG" 2>&1 || die "写 ExecutablePath 失败。"
        plutil -insert "Kernel.Add.$n.MaxKernel"      -string ""                                  "$C" >>"$LOG" 2>&1 || die "写 MaxKernel 失败。"
        plutil -insert "Kernel.Add.$n.MinKernel"      -string ""                                  "$C" >>"$LOG" 2>&1 || die "写 MinKernel 失败。"
        plutil -insert "Kernel.Add.$n.PlistPath"      -string "Contents/Info.plist"                "$C" >>"$LOG" 2>&1 || die "写 PlistPath 失败。"
        say "  新的一项是第 $n 项（PlistBuddy）"
    else
        say "  PlistBuddy 不肯追加（见日志），改用 plutil 整体替换 Kernel -> Add"
        pljson Kernel.Add > "$REPORT/kadd.json" || die "读不出 Kernel -> Add 的内容。"
        if tr -d '[:space:]' < "$REPORT/kadd.json" | grep -q -x '\[\]'; then
            printf '[\n  %s\n]\n' "$KEXT_ENTRY_JSON" > "$REPORT/kadd-new.json"
        else
            # two passes: sed's "$" is the last line of its input, so the comma can only be added after "]" is gone
            sed '$d' "$REPORT/kadd.json" > "$REPORT/kadd-new.json"
            sed -e '$s/[[:space:]]*$//' -e '$s/$/,/' "$REPORT/kadd-new.json" > "$REPORT/kadd-new2.json"
            printf '  %s\n]\n' "$KEXT_ENTRY_JSON" >> "$REPORT/kadd-new2.json"
            mv "$REPORT/kadd-new2.json" "$REPORT/kadd-new.json"
        fi
        plutil -replace Kernel.Add -json "$(cat "$REPORT/kadd-new.json")" "$C" >>"$LOG" 2>&1 || die "plutil 替换 Kernel -> Add 失败。"
    fi

    # read back: the new entry field by field, and the old ones as an unchanged list in front of it
    local got_arch got_bundle got_exec got_plist got_max got_min got_en
    got_arch="$(pbget "Kernel:Add:$n:Arch")";          got_bundle="$(pbget "Kernel:Add:$n:BundlePath")"
    got_exec="$(pbget "Kernel:Add:$n:ExecutablePath")"; got_plist="$(pbget "Kernel:Add:$n:PlistPath")"
    got_max="$(pbget "Kernel:Add:$n:MaxKernel")";      got_min="$(pbget "Kernel:Add:$n:MinKernel")"
    got_en="$(pbget "Kernel:Add:$n:Enabled")"
    if [ "$got_arch" != "x86_64" ] || [ "$got_bundle" != "GP108Bridge.kext" ] || [ "$got_exec" != "Contents/MacOS/GP108Bridge" ] || \
       [ "$got_plist" != "Contents/Info.plist" ] || [ -n "$got_max" ] || [ -n "$got_min" ] || [ "$got_en" != "true" ]; then
        say "  读回来的是：Arch='$got_arch' BundlePath='$got_bundle' ExecutablePath='$got_exec' PlistPath='$got_plist' MaxKernel='$got_max' MinKernel='$got_min' Enabled='$got_en'"
        die "Kernel -> Add 新项读回来和写进去的不一样，配置没有部署。"
    fi
    total="$(pbdicts 'Kernel:Add')"
    i=0
    while [ "$i" -lt "$n" ]; do after="$after
$(pbget "Kernel:Add:$i:BundlePath")"; i=$((i + 1)); done
    if [ "$total" -ne $((n + 1)) ] || [ "$after" != "$before" ] || [ -n "$(pbget "Kernel:Add:$((n + 1)):BundlePath")" ]; then
        say "  原来有 $n 项，现在有 $total 项。"
        say "改动前的清单：$before"
        say "改动后的清单：$after"
        die "Kernel -> Add 的原有条目对不上，配置没有部署。"
    fi
    say "  原有 $n 项一条没动，新的一项读回来核对无误，现在共 $total 项"
}

prepare_config() {     # $1 = original config.plist; edits the copy $C
    local n i k v p e new keys
    cp "$1" "$REPORT/config.original.plist" || return 1
    C="$REPORT/config.plist"
    cp "$1" "$C" || return 1

    add_kext_entry

    # ACPI -> Add: an SSDT that powers the card down must not run. plutil writes the value with an explicit type, and the
    # type is read back, because a string "false" in this place would make OpenCore reject the whole config.
    n="$(pbdicts 'ACPI:Add')"; i=0
    while [ "$i" -lt "$n" ]; do
        p="$(pbget "ACPI:Add:$i:Path")"; e="$(pbget "ACPI:Add:$i:Enabled")"
        say "  ACPI -> Add 第 $i 项：$p（Enabled=$e）"
        if is_dgpu_off_path "$p" && [ "$e" != "false" ]; then
            plutil -replace "ACPI.Add.$i.Enabled" -bool false "$C" >>"$LOG" 2>&1 || die "关不掉 $p。"
            if [ "$(pljson "ACPI.Add.$i.Enabled" | tr -d '[:space:]')" != "false" ] || [ "$(pbget "ACPI:Add:$i:Enabled")" != "false" ]; then
                die "$p 的 Enabled 读回来不是布尔值 false，配置没有部署。"
            fi
            say "      -> 这个 SSDT 会给独显断电，已改成 Enabled=false"
        fi
        i=$((i + 1))
    done

    # boot-args: -wegnoegpu keeps the card out of the PCI tree, so the kext never sees it. The usual key is tried
    # first; the others come from a listing, and the whole file is searched at the end either way.
    : > "$REPORT/nvram-keys.txt"
    "$PB" -c "Print :NVRAM:Add" "$C" 2>/dev/null | sed -n 's/^[[:space:]]*\([0-9A-Za-z-]*\)[[:space:]]*=[[:space:]]*Dict[[:space:]]*{/\1/p' >> "$REPORT/nvram-keys.txt"
    keys="$NVRAM_GUID $(tr '\n' ' ' < "$REPORT/nvram-keys.txt")"
    for k in $keys; do
        v="$(pbget "NVRAM:Add:$k:boot-args")" || continue
        case " $v " in
            *" -wegnoegpu "*)
                new="$(printf '%s\n' "$v" | tr ' ' '\n' | grep -v -x -- '-wegnoegpu' | tr '\n' ' ' | sed -e 's/^ *//' -e 's/ *$//')"
                say "  boot-args：'$v' -> '$new'"
                if [ -n "$new" ]; then
                    plutil -replace "NVRAM.Add.$k.boot-args" -string "$new" "$C" >>"$LOG" 2>&1 || die "改不了 boot-args。"
                    [ "$(pbget "NVRAM:Add:$k:boot-args")" = "$new" ] || die "boot-args 读回来和写进去的不一样，配置没有部署。"
                else
                    plutil -remove "NVRAM.Add.$k.boot-args" "$C" >>"$LOG" 2>&1 || die "删不了 boot-args。"
                fi ;;
        esac
    done
    if grep -q -- '-wegnoegpu' "$C"; then
        die "config.plist 里还留着 -wegnoegpu，没有部署。把这一行带回来：$(grep -n -- '-wegnoegpu' "$C" | head -3)"
    fi
    v="$(pbget "NVRAM:Add:$NVRAM_GUID:boot-args")"
    if [ -n "$v" ]; then say "  现在 NVRAM -> Add -> boot-args：'$v'"; else say "  config.plist 里没有设置 boot-args"; fi
    v="$(pbget "NVRAM:Add:$NVRAM_GUID:csr-active-config")"; say "  csr-active-config：${v:-<没有>}"
    v="$(pbget "Misc:Security:SecureBootModel")";            say "  SecureBootModel：${v:-<没有>}"

    plutil -lint "$C" >>"$LOG" 2>&1 || die "改完的 config.plist 语法检查没过，没有部署。"
    say "  config.plist 改好并通过语法检查：$C"
}

# ---------------------------------------------------------------- what changes the EFI

backup_efi() {
    local m
    m="$(mount_point_of "$OC_PART")"
    if [ -z "$m" ]; then diskutil mount readOnly "$OC_PART" >/dev/null 2>&1; m="$(mount_point_of "$OC_PART")"; fi
    [ -n "$m" ] && [ -d "$m/EFI" ] || die "读不到 $OC_PART 上的 EFI 目录，没有改任何东西。"
    BACKUP="$HOME/gp1050-backup-$TS"
    mkdir -p "$BACKUP"
    cp -R "$m/EFI" "$BACKUP/EFI" || { diskutil unmount "$OC_PART" >/dev/null 2>&1; die "备份 EFI 失败，没有改任何东西。"; }
    diskutil unmount "$OC_PART" >/dev/null 2>&1
    [ -f "$BACKUP/EFI/OC/config.plist" ] || die "备份里没有 config.plist，没有改任何东西。"
    say "原 EFI 已完整备份到 $BACKUP"
}

deploy_kext() {
    local ksrc="$PREBUILT/GP108Bridge.kext" kd
    [ -f "$ksrc/Contents/MacOS/GP108Bridge" ] && [ -f "$ksrc/Contents/Info.plist" ] || die "包里缺 kext：$ksrc"
    [ "$(id -u)" = 0 ] || { say "接下来要改 EFI 分区，需要管理员密码。"; sudo -v || die "拿不到管理员权限，没有改任何东西。"; }
    mount_esp_rw || die "挂不上 EFI 分区 $OC_PART（只读能读，读写挂载失败），没有改任何东西。"
    kd="$OC_MNT/EFI/OC/Kexts"
    sudo mkdir -p "$kd"
    # The original config stays on the EFI partition itself, next to the new one. OpenCore does not read it, and it can
    # be renamed back from any system that can mount a FAT partition, Windows included. It is written once: on a later
    # run the config there is already the edited one, and overwriting the backup with it would leave nothing to restore.
    if sudo test -f "$OC_MNT/EFI/OC/config.gp1050-backup.plist"; then
        say "EFI 分区上已经有一份原版配置（config.gp1050-backup.plist），保留不动。"
    else
        sudo cp "$REPORT/config.original.plist" "$OC_MNT/EFI/OC/config.gp1050-backup.plist" \
            && sudo cmp -s "$REPORT/config.original.plist" "$OC_MNT/EFI/OC/config.gp1050-backup.plist" \
            || { unmount_esp; die "没能把原版 config.plist 备份到 EFI 分区上，没有改任何东西。"; }
    fi
    sudo rm -rf "$kd/GP108Bridge.kext"
    # -X leaves extended attributes behind; without it a copy onto the FAT partition can grow "._" sidecar files
    sudo cp -RX "$ksrc" "$kd/GP108Bridge.kext" || { unmount_esp; die "kext 复制失败。原来的 config.plist 没动。"; }
    sudo find "$kd/GP108Bridge.kext" \( -name '._*' -o -name '.DS_Store' \) -type f -delete 2>/dev/null
    if [ "$(sudo find "$kd/GP108Bridge.kext" -type f | wc -l | tr -d ' ')" != "2" ]; then
        unmount_esp
        die "放进 EFI 的 kext 目录里不止两个文件：$(sudo find "$kd/GP108Bridge.kext" -type f | tr '\n' ' ')。原来的 config.plist 没动。"
    fi
    sudo cp "$C" "$OC_MNT/EFI/OC/config.plist" || { unmount_esp; die "config.plist 复制失败；kext 已放进 EFI，但没有注册，不影响启动。"; }
    sync
    if ! sudo cmp -s "$C" "$OC_MNT/EFI/OC/config.plist" || \
       ! sudo cmp -s "$ksrc/Contents/MacOS/GP108Bridge" "$kd/GP108Bridge.kext/Contents/MacOS/GP108Bridge" || \
       ! sudo cmp -s "$ksrc/Contents/Info.plist" "$kd/GP108Bridge.kext/Contents/Info.plist"; then
        unmount_esp
        die "写进 EFI 的文件读回来和源文件不一样。原 config.plist 在 $REPORT/config.original.plist，放回 EFI/OC/ 就恢复原状。"
    fi
    unmount_esp
    say "已写入 EFI：Kexts/GP108Bridge.kext 和新的 config.plist（读回核对无误）"
    say "原版配置同时留在 EFI 分区上：EFI/OC/config.gp1050-backup.plist"
}

restore_efi() {
    local b m src
    [ "$(id -u)" = 0 ] || { sudo -v || die "拿不到管理员权限，没有改任何东西。"; }
    find_oc_esp || die "找不到带 OpenCore 的 EFI 分区。"
    mount_esp_rw || die "挂不上 EFI 分区，没有改任何东西。"
    m="$OC_MNT"
    # What goes back: the original kept on the EFI partition by the first deploy, else the oldest backup in the home
    # folder. A newer backup would hold the edited config, because every run that finds the kext missing makes one.
    if sudo test -f "$m/EFI/OC/config.gp1050-backup.plist"; then
        src="$m/EFI/OC/config.gp1050-backup.plist"
        say "用 EFI 分区上留的原版配置还原 $OC_PART"
    else
        b="$(ls -d "$HOME"/gp1050-backup-* 2>/dev/null | head -1)"   # names carry the time: the first line is the oldest
        [ -n "$b" ] && [ -f "$b/EFI/OC/config.plist" ] || { unmount_esp; die "没找到原版配置：EFI 分区上没有 config.gp1050-backup.plist，~/gp1050-backup-* 里也没有。没有改任何东西。"; }
        src="$b/EFI/OC/config.plist"
        say "用最早的备份 $b 还原 $OC_PART"
    fi
    sudo rm -rf "$m/EFI/OC/Kexts/GP108Bridge.kext"
    sudo cp "$src" "$m/EFI/OC/config.plist" || { unmount_esp; die "config.plist 还原失败。"; }
    sync
    sudo cmp -s "$src" "$m/EFI/OC/config.plist" || { unmount_esp; die "还原后的 config.plist 和备份不一致。"; }
    unmount_esp
    say "已还原：config.plist 换回原版，GP108Bridge.kext 已从 EFI 删除。重启生效。"
}

# ---------------------------------------------------------------- building on this Mac

build_on_mac() {
    if ! xcode-select -p >/dev/null 2>&1; then
        say "这台 Mac 没有 Xcode 命令行工具。在终端里运行下面这条，装完再运行本脚本 --build："
        say "    xcode-select --install"
        return 1
    fi
    local out="$KIT/built"
    say "用本机的 Xcode 命令行工具编译 kext 和两个工具，输出写到日志……"
    ( cd "$KIT/src" && make clean >/dev/null 2>&1; make ) >>"$LOG" 2>&1 || { say "kext 编译失败，编译器的输出在 $LOG"; return 1; }
    ( cd "$KIT/src" && make -f "$KIT/build/Makefile.rmd" NVFW="$KIT/nvidia-470" ) >>"$LOG" 2>&1 \
        || { say "守护进程编译失败，编译器的输出在 $LOG"; return 1; }
    rm -rf "$out"; mkdir -p "$out"
    cp -R "$KIT/src/build/GP108Bridge.kext" "$out/" && cp "$KIT/src/build/gp108-probe" "$out/" \
        && cp "$KIT/src/build-rmd/gp108-rmd" "$out/" || { say "编译产物不在预期的位置，看 $LOG"; return 1; }
    touch "$KIT/.prefer-built"
    say "编译完成，这次和以后都用 $out 里的文件。"
}

# ---------------------------------------------------------------- tests

run_probe() {   # run_probe <log name> <probe args...>
    local name="$1"; shift
    "$PREBUILT/gp108-probe" "$@" --out "$REPORT/hw" > "$REPORT/$name.txt" 2>&1
    echo "(exit status $?)" >> "$REPORT/$name.txt"
}

tests() {
    local npass nfail powered
    mkdir -p "$REPORT/hw"
    say ""
    say "=== T0：桥接 kext 在这张显卡上能不能工作 ==="
    run_probe probe-1-acpi --dump-acpi
    run_probe probe-2-power-on --power-on
    cat "$REPORT/probe-2-power-on.txt" | tee -a "$LOG"
    ioreg -l -w0 -p IOService > "$REPORT/ioreg.txt" 2>/dev/null
    grep -i -B 6 -A 60 '"vendor-id" = <10de' "$REPORT/ioreg.txt" > "$REPORT/ioreg-nvidia.txt" 2>/dev/null
    ( log show --last 3h --predicate 'process == "kernel"' --style compact 2>/dev/null || true ) | grep -i -E 'GP108|maple' > "$REPORT/kernel-log.txt"
    if [ "$(id -u)" != 0 ] && sudo -n true 2>/dev/null; then sudo dmesg 2>/dev/null | grep -i -E 'GP108|maple' >> "$REPORT/kernel-log.txt"; fi
    say "kext 的内核日志（最近 3 小时里匹配的 $(wc -l < "$REPORT/kernel-log.txt" | tr -d ' ') 行，最多显示 40 行）："
    head -40 "$REPORT/kernel-log.txt" | tee -a "$LOG"
    npass="$(grep -c '\[PASS\]' "$REPORT/probe-2-power-on.txt")"
    nfail="$(grep -c '\[FAIL\]' "$REPORT/probe-2-power-on.txt")"
    powered="$(grep -c 'Powered ON' "$REPORT/probe-2-power-on.txt")"
    say ""
    say "T0 结果：PASS $npass 项，FAIL $nfail 项"
    if [ "$powered" = 0 ]; then
        say "显卡没有上电（PowerOn 失败），后面的测试没有跑。"
        return 1
    fi
    if [ "$npass" -lt 3 ] || [ "$nfail" -gt 0 ]; then
        say "T0 没有全过，按计划不往下做 T1。"
        return 1
    fi
    if ! grep -q 'VBIOS.*bytes (Source: \(ACPI _ROM\|BAR0\)' "$REPORT/probe-2-power-on.txt"; then
        say "没有拿到 VBIOS，RM 起不来，按计划不往下做 T1。"
        return 1
    fi
    say "T0 通过。"
    return 0
}

run_daemon() {
    local pid i
    say ""
    say "=== T1：守护进程加载 NVIDIA RM（第一次真正初始化这张显卡）==="
    say "最多跑 40 秒然后自己退出。如果机器卡死或重启：重启后运行 bash run.sh --test，并把能带回来的报告给我。"
    [ -f "$NVKERNEL" ] || { say "缺文件 $NVKERNEL，T1 没做。"; return 1; }
    [ -x "$PREBUILT/gp108-rmd" ] || { say "缺文件 $PREBUILT/gp108-rmd，T1 没做。"; return 1; }
    ( export GP108_IDLE_OFF_SEC=40
      cd "$REPORT" && exec "$PREBUILT/gp108-rmd" "$NVKERNEL" > "$REPORT/rmd.log" 2>&1 ) &
    pid=$!
    i=0
    while [ "$i" -lt 100 ]; do
        sleep 1
        kill -0 "$pid" 2>/dev/null || break
        i=$((i + 1))
    done
    if kill -0 "$pid" 2>/dev/null; then
        say "100 秒了还没退出，发 SIGINT 让它结束。"
        kill -INT "$pid" 2>/dev/null
        i=0
        while [ "$i" -lt 15 ] && kill -0 "$pid" 2>/dev/null; do sleep 1; i=$((i + 1)); done
        kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null
    fi
    wait "$pid" 2>/dev/null
    if [ ! -s "$REPORT/rmd.log" ]; then
        say "守护进程没有留下任何输出（rmd.log 是空的）。看下面 system.txt 之外的这个文件：$REPORT/rmd.log"
        return 1
    fi
    say "--- rmd.log 里带 [gp108 的行（最多 60 行）："
    grep -a -E '\[gp108' "$REPORT/rmd.log" | head -60 | tee -a "$LOG"
    run_probe probe-3-power-off --power-off
    return 0
}

collect_system_info() {
    {
        echo "date: $(date)"
        echo "macOS: $(sw_vers 2>/dev/null | tr '\n' ' ')"
        echo "kernel: $(uname -r)   arch: $(uname -m)"
        echo "csrutil: $(csrutil status 2>&1 | tr '\n' ' ')"
        echo "boot-args (nvram): $(nvram boot-args 2>/dev/null | tr -d '\000')"
        echo "OpenCore version: $(nvram 4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102:opencore-version 2>/dev/null | tr -d '\000')"
        echo "bridge kext loaded (kmutil): $(kmutil showloaded --list-only 2>/dev/null | grep -c -i GP108Bridge)"
        echo "bridge service in ioreg: $(ioreg -w0 -l 2>/dev/null | grep -c 'com_maple_driver_GP108Bridge')"
        echo "NVIDIA PCI devices known to macOS:"
        ioreg -rc IOPCIDevice -w0 2>/dev/null | grep -E '^[[:space:]]*\+-o |"vendor-id"|"device-id"|"class-code"|"IOName"|"model"' | grep -i -B3 -A4 '10de' | head -40
    } > "$REPORT/system.txt" 2>&1
    cat "$REPORT/system.txt" | tee -a "$LOG"
}

summary() {
    local S="$REPORT/SUMMARY.txt"
    {
        echo "system:"; sed 's/^/  /' "$REPORT/system.txt"
        echo ""; echo "probe (power on):"
        grep -a -E 'PCI ID|PCI BDF|ACPI Path|PCIe Link|Power State|PMC_BOOT_0|VRAM Strap|BAR[013]|VBIOS|MSI|Die Temp|PowerOn result|\[PASS\]|\[FAIL\]|exit status|not found|failed' "$REPORT/probe-2-power-on.txt" 2>/dev/null | sed 's/^/  /'
        if [ -f "$REPORT/rmd.log" ]; then
            echo ""; echo "daemon (rmd.log, lines with [gp108 or an error):"
            grep -a -i -E '\[gp108|error|fail|refused|unsupported|invalid|panic|trap|fault' "$REPORT/rmd.log" | head -80 | sed 's/^/  /'
        fi
    } > "$S" 2>/dev/null
    say ""
    say "================ 结果摘要（完整内容在 SUMMARY.txt）================"
    cat "$S" | tee -a "$LOG"
}

# ---------------------------------------------------------------- main

say "gp1050-kit  $(date)  模式：$MODE"
[ "$(uname -s)" = "Darwin" ] || { echo "这个脚本要在那台装了 macOS 的 Dell 上运行，不是在 Windows 上。"; exit 1; }
[ "$(uname -m)" = "x86_64" ] || die "这台机器不是 Intel（x86_64）：$(uname -m)。"
have_cmd diskutil || die "找不到 diskutil。"

if [ "$MODE" = restore ]; then restore_efi; exit $?; fi

if [ -f "$KIT/.prefer-built" ] && [ -x "$KIT/built/gp108-probe" ] && [ -x "$KIT/built/gp108-rmd" ]; then PREBUILT="$KIT/built"; fi
if [ "$MODE" = build ]; then build_on_mac || exit 1; PREBUILT="$KIT/built"; fi

xattr -cr "$KIT" 2>/dev/null
chmod +x "$PREBUILT/gp108-probe" "$PREBUILT/gp108-rmd" 2>/dev/null
[ -x "$PREBUILT/gp108-probe" ] && [ -x "$PREBUILT/gp108-rmd" ] || die "找不到可执行的 $PREBUILT/gp108-probe 和 gp108-rmd"
say "使用的程序：$PREBUILT"

collect_system_info

# Does the prebuilt probe run at all, and is the bridge kext loaded?
mkdir -p "$REPORT/hw"
"$PREBUILT/gp108-probe" --out "$REPORT/hw" > "$REPORT/probe-0.txt" 2>&1
RC=$?
say ""
if [ "$RC" = 0 ]; then
    say "桥接 kext 已经加载，探针能跟它通话。直接做测试。"
else
    if grep -q 'service not found' "$REPORT/probe-0.txt"; then
        say "探针程序能在这台 Mac 上运行，但桥接 kext 还没加载。"
        if [ "$MODE" = test ]; then die "kext 没加载。先运行 bash run.sh（不加参数）把它放进 OpenCore。"; fi
        find_oc_esp || die "找不到带 OpenCore 的 EFI 分区（没有任何 EFI 分区上有 EFI/OC/config.plist）。"
        say "OpenCore 的 EFI 分区：$OC_PART"
        backup_efi
        prepare_config "$BACKUP/EFI/OC/config.plist"
        say ""
        say "要做的改动：把 GP108Bridge.kext 放进 $OC_PART 的 EFI/OC/Kexts，并用上面改好的 config.plist 替换原来的。"
        say "内屏接在核显上，这个 kext 不碰显示。最坏的情况是它加载失败，重启后运行 bash run.sh --restore 还原。"
        ask "现在改 EFI 吗？" || die "按你的选择没有改 EFI。想好了再运行 bash run.sh。"
        deploy_kext
        say ""
        say "下一步：重启，进系统后再运行一次  bash run.sh  —— 那一次会自动做测试，并在桌面生成报告。"
        exit 0
    fi
    say "预编译的探针在这台 Mac 上跑不起来，退出码 $RC："
    cat "$REPORT/probe-0.txt" | tee -a "$LOG"
    say "先清掉隔离属性再试一次：xattr -cr \"$KIT\" && bash run.sh --test"
    say "还不行就在这台 Mac 上自己编译（需要 Xcode 命令行工具）：bash run.sh --build"
    exit 1
fi

if tests; then
    if [ "$NO_T1" = 1 ]; then
        say ""
        say "按 --no-t1 的要求，T0 之后停在这里，没有启动 NVIDIA RM（T1）。"
        say "要做 T1：先存好东西，再运行  bash run.sh --test  （不带 --no-t1）。"
    else
        run_daemon
    fi
fi
summary
ZIP="$HOME/Desktop/gp1050-report-$TS.zip"
if have_cmd zip; then
    if ( cd "$KIT" && rm -f "$ZIP" && zip -r -q "$ZIP" "$(basename "$REPORT")" ); then
        say ""
        say "报告已打包：$ZIP   把这个文件带回来给我。"
    else
        say "打包失败，把整个目录带回来：$REPORT"
    fi
else
    say "报告目录（没有 zip 命令，把整个目录带回来）：$REPORT"
fi
