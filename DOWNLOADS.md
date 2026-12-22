# 仓库里没有的、从公开地址下载的东西

这个仓库不放任何第三方的二进制文件。下面每一样都写在公开的地址上，用的时候再下载。
所有地址和校验值都在 2026-12-22 重新核对过：按这里的地址下载，得到的文件和当初做这个项目时用的逐文件相同。

核对方法，macOS 自带的就够：`shasum -a 256 <文件>`。

## 一览

| 东西 | 用途 | 大小 | 怎么取 |
|---|---|---|---|
| NVIDIA FreeBSD 驱动包 470.256.02 | kit 要用的 40 个文件，含 `nv-kernel.o`。**在 Mac 上开始之前必须有** | 99.5 MB | `bash tools/fetch-nvidia-470.sh` |
| 上游作者的安装包 `NVIDIA-MX250-Driver-1.1.0.pkg` | 参考。`prebuilt-upstream/` 里的 kext 取自它 | 4.9 MB | 直接下载，核对校验值 |
| NullMoth `nvidia-macos-driver` | 参考：T2 到 T4 | 7.5 MB | 按提交号下载，或 `git clone` |
| NVIDIA `open-gpu-kernel-modules` 610.57.04 | 参考：唯一能读到的 RM 源码 | 27.4 MB | 直接下载，核对校验值 |
| Mesa 26.3.1 | T2（NVK）才用 | 91.7 MB | 直接下载，核对校验值 |
| mx250-macos-driver（上游源码） | 仓库里已有完整快照 `route-b/upstream/`，一般不用再下 | 2.5 MB | 按提交号下载 |
| Zig 0.17.1、macOS 15.5 SDK | 只在 Windows 上交叉编译才用 | 100 MB + 49.9 MB | `bash tools/bench/setup.sh` |

## NVIDIA FreeBSD 驱动包 470.256.02

```
https://us.download.nvidia.com/XFree86/FreeBSD-x86_64/470.256.02/NVIDIA-FreeBSD-x86_64-470.256.02.tar.xz
99,491,020 字节
sha256 40d787fae82d653893b08afac4e0ec37a88f37154406bfb13d02bfc986881f5c
```

`bash tools/fetch-nvidia-470.sh` 下载整包，核对上面的校验值，再按 `route-b/third_party.manifest` 逐个核对后，
把需要的 40 个文件放到 `route-b/third_party/nv_rm_freebsd/`。只用到 curl、tar、shasum 和其他系统自带的命令；
2026-12-22 在 Git Bash 上实测过，取回的文件和当初手工留下的一份逐字节相同。macOS 上还没有跑过。

许可：NVIDIA 的驱动许可。只给自己用，不要再分发。kit 和交接包的 zip 里有这些二进制，所以它们不放进这个仓库。

## 上游作者的安装包

```
https://github.com/iyllyt/mx250-macos-driver/releases/download/v1.1.0/NVIDIA-MX250-Driver-1.1.0.pkg
4,869,121 字节
sha256 12d97f4cad911abeefc0046326919332df5982ab74fd816fdbb5d79145535437
```

不要安装它：它是给作者的 MX250 用的。只作参考，`pkgutil --expand-full NVIDIA-MX250-Driver-1.1.0.pkg 某个目录` 可以解开看。
里面除了 kext，还有作者用 Apple 工具链编好的 `libvulkan_nouveau.dylib`、他那张卡的 VBIOS 和 `gp108/` 固件。

## NullMoth nvidia-macos-driver（GPL-3.0）

提交 `9b26f2568be635f99f492371d9d409112d43a1a7`。

```
https://codeload.github.com/nullmoth/nvidia-macos-driver/tar.gz/9b26f2568be635f99f492371d9d409112d43a1a7
7,549,057 字节（2026-12-22 下载）
sha256 6d1d5b5d00125ed0120225272b3b9213961b54cb24a1b357997633ce268c2639
```

或者 `git clone https://github.com/nullmoth/nvidia-macos-driver` 之后 `git checkout` 这个提交。

GitHub 打的源码归档，字节会随顶层目录名变化：按 `main` 下载和按提交号下载，字节不同，内容相同。所以这个校验值
对不上时，以提交号为准。2026-12-22 核对过：按上面的地址下载的 1740 个文件，和当初保存的快照逐文件相同。

## NVIDIA open-gpu-kernel-modules 610.57.04（MIT / GPL-2.0）

```
https://github.com/NVIDIA/open-gpu-kernel-modules/archive/refs/tags/610.57.04.tar.gz
27,423,633 字节
sha256 619d7b5ce1f79c3211afdbf87d02b2174d268b10d005c5b8f994be22299be681
```

这是 610 版的开源 RM。kit 里跑的是 470 版的闭源 RM，两者不是同一份代码，只能拿来对照结构和寄存器名。

## Mesa 26.3.1

```
https://archive.mesa3d.org/mesa-26.3.1.tar.xz
91,661,844 字节
sha256 4e4e438eac7b840a9383988cbb7c08dad8041da544b9319fc26d319fa7348961
```

上游的补丁 `route-b/upstream/patches/mesa-26.3.1-macos-nvk.patch` 能干净地套在它上面。

## mx250-macos-driver（上游源码，主体 MIT）

提交 `b57287054c5435349053c8f600e07afbfbc43f9d`。

```
https://codeload.github.com/iyllyt/mx250-macos-driver/tar.gz/b57287054c5435349053c8f600e07afbfbc43f9d
2,474,945 字节（2026-12-22 下载）
sha256 948b27b977a5d53ab907308f86acdf7fc76f41af71e8b4f66e3f9ecd9e80dcfa
```

仓库里的 `route-b/upstream/` 就是这个提交的完整快照，150 个文件，2026-12-22 核对过逐文件相同，所以一般不用再下。
字节同样随顶层目录名变化，以提交号为准。

## Zig 0.17.1 和 macOS 15.5 SDK（只在 Windows 上交叉编译才用）

```
https://ziglang.org/download/0.17.1/zig-x86_64-windows-0.17.1.zip
100,343,666 字节
sha256 b03f477a1943673e02aca0f570e8030dffd536ce1f45cbc4d3326ec31159562e

https://github.com/alexey-lysiuk/macos-sdk/releases/download/15.5/MacOSX15.5.tar.xz
49,921,620 字节
sha256 5096f730e9935adbd99d4bb082c3c6c01c077d966405ee4ae45705521476332e
```

`tools/bench/setup.sh` 会按需下载并核对这两个校验值（SDK 它走的是 GitHub API 的资源地址，编号 312339603）。
在 Mac 上给这台 Mac 自己编译不需要这两样，用 Xcode 命令行工具就行。

## 零散的参考

- linux-firmware 里 NVIDIA 固件的许可：<https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain/LICENSES/LICENCE.nvidia>。副本在 `licenses/LICENCE.nvidia`。
- nouveau 的芯片号表（GP107 是 `0x137` 的依据）：<https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/drivers/gpu/drm/nouveau/nvkm/engine/device/base.c>。
- NullMoth 项目里和 Pascal 有关的三个 issue：
  <https://github.com/nullmoth/nvidia-macos-driver/issues/777>、
  <https://github.com/nullmoth/nvidia-macos-driver/issues/802>、
  <https://github.com/nullmoth/nvidia-macos-driver/issues/14>。
- `libnvmtl_translate.dylib`：上游 Metal 拦截层运行时要用的 LGPL-3.0 组件，上游 README 说不在它的仓库里。
  公开的下载地址没有查到。NullMoth 源码的 `translator/` 是同类的翻译器，是不是同一个东西没有核实。
