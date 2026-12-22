#!/bin/bash
# Assembles handoff/gp1050-handoff/ and writes handoff/gp1050-handoff-<date>.zip next to it, for the AI assistant
# working on the hackintosh: the kit, the reference material that Mac may not be able to download, and the
# Windows-side sources. Run from Git Bash on the Windows machine this project lives on.
#
# The kit is rebuilt first, so the bundle cannot carry a run.sh older than kit-src/run.sh (tools/make-kit.sh runs
# the run.sh regression before it builds). The reference material is downloaded data: it is only copied, after each
# file's checksum is checked against what it was saved with on 2026-12-22. Nothing in it is executed or extracted
# to disk here. Where each download comes from is in DOWNLOADS.md; the two GitHub source archives differ in bytes
# from the ones that address gives for the commit id (the top folder name is part of the archive), so this script
# only takes the copies saved on 2026-12-22.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
H="$ROOT/handoff"
OUT="$H/gp1050-handoff"
DL="${GP1050_DOWNLOADS:-/tmp/nullmoth-src-fA1xVS}"            # downloads of 2026-12-22 on this machine
PKG="${GP1050_MXPKG:-/tmp/mxpkg-dl/NVIDIA-MX250-Driver-1.1.0.pkg}"

# the reference material: source file, name in the bundle, sha256 it was saved with
REF_NULLMOTH="$DL/repo.tar.gz";            SHA_NULLMOTH=958539eebddf3c83377cb372b69715e68fce885cf4c744b74ddb321546e2e684
REF_OGKM="$DL/ogkm610.tar.gz";             SHA_OGKM=619d7b5ce1f79c3211afdbf87d02b2174d268b10d005c5b8f994be22299be681
REF_MX250="$DL/mx250-main.tar.gz";         SHA_MX250=184d69d25162d639e4790c234f2c8a52c486831d7a5ee335fd082897fa1f483b
SHA_PKG=12d97f4cad911abeefc0046326919332df5982ab74fd816fdbb5d79145535437

sha_of() { sha256sum "$1" | cut -d' ' -f1; }
size_of() { wc -c < "$1" | tr -d ' '; }
checked() {   # checked <file> <sha256> -> prints the file name; stops if it is missing or not what was saved
    [ -f "$1" ] || { echo "missing: $1" >&2; exit 1; }
    [ "$(sha_of "$1")" = "$2" ] || { echo "not the file that was saved on 2026-12-22: $1" >&2; exit 1; }
}

for f in "$REF_NULLMOTH" "$REF_OGKM" "$REF_MX250" "$PKG" "$DL/issue777.md" "$DL/issue802-report.md" "$DL/issue14-comments.md"; do
    [ -f "$f" ] || { echo "missing: $f" >&2; exit 1; }
done
checked "$REF_NULLMOTH" "$SHA_NULLMOTH"; checked "$REF_OGKM" "$SHA_OGKM"; checked "$REF_MX250" "$SHA_MX250"; checked "$PKG" "$SHA_PKG"
# the reference snapshot of the upstream and the tree the kit is built from must be the same code
for f in rm_macos/gp108_rmd.c kext/GP108Bridge.cpp kext/Info.plist; do
    tar -xzOf "$REF_MX250" "mx250-macos-driver-main/$f" | cmp -s - "$ROOT/route-b/upstream/$f" \
        || { echo "reference/mx250 tarball and route-b/upstream differ: $f" >&2; exit 1; }
done
[ "$(tar -tzf "$REF_NULLMOTH" | head -1)" = "nvidia-macos-driver-main/" ] || { echo "unexpected root in the NullMoth tarball" >&2; exit 1; }
[ "$(tar -tzf "$REF_OGKM" | head -1)" = "open-gpu-kernel-modules-610.57.04/" ] || { echo "unexpected root in the open-gpu-kernel-modules tarball" >&2; exit 1; }

# 1. the kit, rebuilt from kit-src (make-kit.sh has run the regression by the time it returns)
bash "$ROOT/tools/make-kit.sh"
cmp -s "$ROOT/kit/gp1050-kit/run.sh" "$ROOT/kit-src/run.sh" || { echo "the kit's run.sh is not kit-src/run.sh" >&2; exit 1; }

# 2. the bundle
rm -rf "$OUT"
mkdir -p "$OUT/reference/nullmoth-issues" "$OUT/dev/kit-src" "$OUT/dev/route-b" "$OUT/dev/docs" "$OUT/dev/upstream"
cp "$ROOT/handoff-src/HANDOFF.md" "$ROOT/handoff-src/README.txt" "$OUT/"
cp -R "$ROOT/kit/gp1050-kit" "$OUT/kit"
cp "$REF_NULLMOTH" "$OUT/reference/nullmoth-nvidia-macos-driver-9b26f256.tar.gz"
cp "$REF_OGKM"    "$OUT/reference/nvidia-open-gpu-kernel-modules-610.57.04.tar.gz"
cp "$REF_MX250"   "$OUT/reference/mx250-macos-driver-v2.0.0-b5728705.tar.gz"
cp "$PKG"         "$OUT/reference/NVIDIA-MX250-Driver-1.1.0.pkg"
cp "$DL/issue777.md" "$DL/issue802-report.md" "$DL/issue14-comments.md" "$OUT/reference/nullmoth-issues/"
cp "$ROOT/kit-src/run.sh" "$ROOT/kit-src/README.txt" "$OUT/dev/kit-src/"
cp -R "$ROOT/tools" "$OUT/dev/tools"
cp "$ROOT/route-b/README.md" "$OUT/dev/route-b/"
cp -R "$ROOT/route-b/patches" "$ROOT/route-b/patched" "$ROOT/route-b/build" "$OUT/dev/route-b/"
cp "$ROOT/docs/findings.md" "$ROOT/docs/plan.md" "$ROOT/docs/results.md" "$OUT/dev/docs/"
cmp -s "$ROOT/docs/findings.md" "$OUT/kit/docs/findings.md" || { echo "kit/docs and dev/docs would differ: findings.md" >&2; exit 1; }
cp "$ROOT/upstream/nullmoth-legacyrm-findings.md" "$OUT/dev/upstream/"

{
    echo "这个目录里的东西都是 2026-12-22 从公开的地方下载的原件，没有改动过，只读。校验值是 SHA-256。"
    echo ""
    echo "nullmoth-nvidia-macos-driver-9b26f256.tar.gz"
    echo "  来源    https://github.com/nullmoth/nvidia-macos-driver  main 分支，提交 9b26f256"
    echo "  解开后  nvidia-macos-driver-main/"
    echo "  许可    GPL-3.0（见其中的 LICENSE、NOTICE、licenses/）"
    echo "  大小    $(size_of "$REF_NULLMOTH") 字节"
    echo "  sha256  $SHA_NULLMOTH"
    echo ""
    echo "nvidia-open-gpu-kernel-modules-610.57.04.tar.gz"
    echo "  来源    https://github.com/NVIDIA/open-gpu-kernel-modules  标签 610.57.04"
    echo "  解开后  open-gpu-kernel-modules-610.57.04/"
    echo "  许可    MIT / GPL-2.0"
    echo "  说明    这是 610 版的开源 RM。kit 里跑的是 470 版的闭源 RM，两者不是同一份代码，只能拿来对照结构和寄存器名。"
    echo "  大小    $(size_of "$REF_OGKM") 字节"
    echo "  sha256  $SHA_OGKM"
    echo ""
    echo "mx250-macos-driver-v2.0.0-b5728705.tar.gz"
    echo "  来源    https://github.com/iyllyt/mx250-macos-driver  提交 b5728705（v2.0.0）"
    echo "  解开后  mx250-macos-driver-main/"
    echo "  许可    见其中的 README（主体 MIT）"
    echo "  说明    上游原版，没有打补丁。kit/src 是它加上移植补丁之后的版本。"
    echo "  大小    $(size_of "$REF_MX250") 字节"
    echo "  sha256  $SHA_MX250"
    echo ""
    echo "NVIDIA-MX250-Driver-1.1.0.pkg"
    echo "  来源    https://github.com/iyllyt/mx250-macos-driver/releases  v1.1.0 的安装包"
    echo "  说明    上游作者预编译的整套东西，给作者的 MX250 用的。kit/prebuilt/GP108Bridge.kext 取自它。"
    echo "          不要在这台机器上安装它。只作参考：pkgutil --expand-full NVIDIA-MX250-Driver-1.1.0.pkg 某个目录 可以解开看。"
    echo "  大小    $(size_of "$PKG") 字节"
    echo "  sha256  $SHA_PKG"
    echo ""
    echo "nullmoth-issues/"
    echo "  来源    https://github.com/nullmoth/nvidia-macos-driver/issues/777、/802、/14（评论），文字记录"
    echo ""
    echo "没有放进来的："
    echo "  Mesa 26.3.1 官方发行包"
    echo "    https://archive.mesa3d.org/mesa-26.3.1.tar.xz   91,661,844 字节"
    echo "    sha256 4e4e438eac7b840a9383988cbb7c08dad8041da544b9319fc26d319fa7348961"
    echo "  NVIDIA FreeBSD 驱动包整包（kit/nvidia-470/ 是其中需要的部分）"
    echo "    https://us.download.nvidia.com/XFree86/FreeBSD-x86_64/470.256.02/NVIDIA-FreeBSD-x86_64-470.256.02.tar.xz"
    echo "    整包 sha256 40d787fae82d653893b08afac4e0ec37a88f37154406bfb13d02bfc986881f5c"
} > "$OUT/reference/SOURCES.txt"

( cd "$OUT" && find . -type f ! -name SHA256SUMS.txt -print0 | sort -z | xargs -0 sha256sum | sed 's/^\([0-9a-f]*\) \*/\1  /' > SHA256SUMS.txt )
( cd "$OUT" && sha256sum -c --quiet SHA256SUMS.txt ) || { echo "SHA256SUMS.txt does not match the bundle" >&2; exit 1; }

# nothing macOS may have left behind; no Windows line endings in anything the Mac will read as text
if find "$OUT" -name '._*' -o -name '.DS_Store' -o -name 'nul' | grep -q .; then echo "stray files in the bundle:" >&2; find "$OUT" -name '._*' -o -name '.DS_Store' -o -name 'nul' >&2; exit 1; fi
( cd "$OUT" && find . -path ./reference -prune -o -type f \
    \( -name '*.md' -o -name '*.txt' -o -name '*.sh' -o -name '*.js' -o -name '*.c' -o -name '*.h' -o -name '*.cpp' -o -name '*.hpp' \
       -o -name '*.py' -o -name '*.m' -o -name '*.patch' -o -name 'Makefile*' -o -name 'mx250-metal-run' \) -print0 ) \
    | ( cd "$OUT" && xargs -0 node "$ROOT/tools/bench/crcheck.js" ) | grep -v 'CR=0 ' && { echo "carriage returns in the bundle" >&2; exit 1; } || true

DATE="$(date +%Y%m%d)"
ZIP="$H/gp1050-handoff-$DATE.zip"
rm -f "$ZIP"
node "$ROOT/tools/make-zip.js" "$OUT" "$ZIP" || { echo "writing the zip failed" >&2; exit 1; }
node "$ROOT/tools/zipcheck.js" "$ZIP" gp1050-handoff/HANDOFF.md gp1050-handoff/README.txt gp1050-handoff/SHA256SUMS.txt \
    gp1050-handoff/kit/run.sh gp1050-handoff/kit/prebuilt/gp108-rmd gp1050-handoff/kit/nvidia-470/src/nvidia/nv-kernel.o \
    gp1050-handoff/reference/SOURCES.txt gp1050-handoff/reference/NVIDIA-MX250-Driver-1.1.0.pkg \
    gp1050-handoff/reference/nullmoth-nvidia-macos-driver-9b26f256.tar.gz \
    gp1050-handoff/reference/nullmoth-issues/issue777.md gp1050-handoff/dev/kit-src/run.sh gp1050-handoff/dev/tools/make-handoff.sh \
    || { echo "the zip is not a usable zip archive" >&2; exit 1; }
unzip -tq "$ZIP" >/dev/null || { echo "unzip -t does not accept the zip" >&2; exit 1; }

echo "bundle: $OUT  ($(find "$OUT" -type f | wc -l) files, $(du -sh "$OUT" | cut -f1))"
unzip -l "$ZIP" | tail -1
ls -l "$ZIP"
sha256sum "$ZIP"
