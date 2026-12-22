# 第三方组件的声明

这个仓库里有一部分内容来自别的项目，许可以下逐项列出。本项目自己写的部分（`kit-src/`、`tools/`、
`route-b/patches/`、`route-b/build/`、`handoff-src/`、`docs/`）还没有声明许可，声明之前保留所有权利。

## mx250-macos-driver

<https://github.com/iyllyt/mx250-macos-driver>，v2.0.0（提交 `b5728705`）。

- `route-b/upstream/` 是它完整的源码快照，未改动。
- `prebuilt-upstream/GP108Bridge.kext` 是作者在 v1.1.0 发布包里编好的桥接内核扩展，原样使用。
- `route-b/patched/` 和 `route-b/patches/` 以它的三个源文件为基础。

它的 README 声明的许可：

| 部分 | 许可 |
|---|---|
| 作者自己的代码：`kext/`、`include/`、`rm_macos/`、`mesa_macos/`、`tools/` 等 | MIT License |
| `rm_macos/sdk_inc/`，取自 NVIDIA 的 open-gpu-kernel-modules | MIT License |
| `nvkm_macos/`，Linux nouveau/nvkm 的后备实现 | MIT / GPL-2.0 |
| `firmware/nvidia/gp108/`，取自 linux-firmware | NVIDIA 的再分发许可，全文见 `licenses/LICENCE.nvidia` |

上游的 README 只写了 “MIT License”，没有给出单独的版权行和许可全文。这里按上游仓库的账号署名，附上 MIT License 全文：

```
MIT License

Copyright (c) iyllyt (mx250-macos-driver)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## NVIDIA 的固件

`route-b/upstream/firmware/nvidia/gp108/` 下的 20 个文件是 NVIDIA 的 GP108 固件，原样取自
<https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git>。它们受
`licenses/LICENCE.nvidia` 约束：可以原样再分发，条件是不改动二进制，并且随附许可文本。`licenses/LICENCE.nvidia`
是 linux-firmware 里 `LICENSES/LICENCE.nvidia` 的原样副本（2026-12-22 取）。

## NVIDIA 的闭源二进制不在这个仓库里

`nv-kernel.o` 和 `nv-modeset-kernel.o` 取自 NVIDIA 的 FreeBSD 驱动包 470.256.02，受 NVIDIA 的驱动许可约束，
不从这里再分发。`tools/fetch-nvidia-470.sh` 直接从 NVIDIA 下载，核对校验值后放到 `route-b/third_party/`。
