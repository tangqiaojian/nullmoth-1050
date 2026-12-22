# 计划

原则：每一步都有明确的验收输出，失败就停下来分析，不带病往下走。改 EFI 之前先备份。

## 分工

- 我：读代码、写脚本和补丁、在这台 Windows 上交叉编译和测试、分析你带回的报告、决定下一步。
- 你：把包拷到 Dell G3 上，运行一条命令，重启，把桌面上的报告 zip 带回来。

## 现在的状态（2026-12-22）

给那台机器的包做好了：`kit/gp1050-kit-<日期>.zip`。拷过去运行 `bash run.sh`，不需要在那台机器上装编译工具。

- kext 用上游作者发布的预编译版（已核实与 v2.0.0 源码一致，见 `findings.md` §3）。
- 探针和守护进程是在这台 Windows 上交叉编译的 macOS 程序，带移植补丁。
- `run.sh` 负责：备份 EFI、改 config.plist、部署、测试、打包报告、还原。它的流程在测试台上走通了，但没有在真机上运行过。

**还没有任何一行代码在真机上运行过。**

## T0：桥接 kext 在 GTX 1050 上起来

目的：验证 `GP108Bridge.kext` 在这台机器的 GP107 上能映射 BAR、读到显卡信息、拿到 VBIOS、控制供电。这是路线 B 的地基。

`run.sh` 第一次运行把 kext 放进 OpenCore；重启后第二次运行自动做测试。验收看报告里的 `probe-2-power-on.txt`：

1. PCI ID 是 `10de:1c8d`（或 `1c8c`），`PMC_BOOT_0` 高位是 `0x137`。
2. `PowerOn result` 是 `0x0`。
3. VBIOS 校验通过，导出了 ROM 文件。
4. `[1] BAR0 MMIO & PTIMER`、`[2] DMA`、`[3] IOSurface pin` 三段都是 PASS。

每一行的含义见 `results.md`。T0 不过，脚本不会做 T1。

## T1：守护进程加载 NVIDIA RM

T0 通过后，`run.sh` 接着运行守护进程（最多 40 秒）。它把 NVIDIA 470.256.02 的 RM 原样加载到用户态并初始化显卡。

验收：`rmd.log` 里 `[gp108-rmd] chip:` 那一行显示 GP107、3 个 GPC、5 个 TPC、正确的显存和型号；前面有 `rm_init_adapter() completed`；后面有 `Ready on /tmp/gp108_rmd.sock` 且频率不为 0。

如果 RM 在 GP107 上起不来，退回 v1.1 的路线（nouveau，基础频率），需要把 `nvkm_macos/device_gp108.c` 移植到 GP107 并补 GP107 固件，工作量更大，性能低 5 倍左右。

## T2：NVK 在 GP107 上出第一帧

编译带上游补丁的 Mesa 26.3.1 NVK，跑作者自带的 `gp108_vulkan_selftest` 和 `vkcube`。上游没有给出 Mesa 的构建方法，要自己写，需要 meson、ninja、LLVM、Rust（NAK 是 Rust 写的）。等 T1 通过后再做，因为构建方法取决于 T1 查出来的芯片参数走哪条路。

验收：`vkcube` 在窗口里正确渲染；`mx250-bench` 给出 FP32 和显存带宽数字。

## T3：Metal 拦截层

需要 NullMoth 发布包里的 `libnvmtl_translate.dylib`（LGPL）。先跑作者的 `mx250-metal-demo`，再试一个真实程序（llama.cpp 的 Vulkan 后端不经过这一层，可以在 T2 之后直接试）。

## T4：让 1050 点亮 HDMI（外接屏，未开始）

目的：外接屏接在 1050 上，所以要让 1050 自己输出视频，并带加速。前面几步都不做这件事。

不需要反编译。需要的四个部分：

| 部分 | 来源 | 状态 |
|---|---|---|
| 显示模块（NVKMS） | NVIDIA 470 包里的 `nv-modeset-kernel.o`，1.5 MB，原样加载 | 二进制已有（`route-b/third_party/nv_rm_freebsd/src/nvidia-modeset/`） |
| 显示模块的 macOS 系统接口层 | NullMoth 的 `kexts/NVRM/os-nvkms-xnu.cpp`（GPL） | 要移植到 470 版接口 |
| 帧缓冲 kext（把显示交给 WindowServer） | NullMoth 的 `kexts/NVRM/fb/nvrm-fb.cpp`（GPL） | 要改成经 IPC 调用户态的显示模块 |
| RM | T1 的守护进程 | 等 T1 |

没人在 Pascal 上做过这件事。估计是计算跑通（T2）之后数周的工作，每一步都要上机。放在 T2 之后。

## 路线 A（不在这台机器上做）

NullMoth 的 Pascal 路线只支持 macOS 26，这台机器是 15，装不上。`upstream/nullmoth-legacyrm-findings.md` 是给他们的 issue 草稿，发不发由你决定；对这台机器没有直接帮助。

## 已知风险

- 全程没有任何人在 GP107 上跑过这套东西。
- 交叉编译出来的两个 macOS 程序没有在 Mac 上运行过；`run.sh` 也没在真机上运行过。`run.sh` 里对 macOS 自带工具行为的假设都配有回读核对，对不上就停下。
- 改 OpenCore 配置最坏的情况是重启后 OpenCore 报配置错误。原版配置同时留在用户目录和 EFI 分区上（`EFI/OC/config.gp1050-backup.plist`），从 Windows 也能改回来，步骤在包里的 `README.txt`。
- T1 第一次真正初始化显卡，卡死或重启是有可能的。重启后系统里没有残留。补丁把上游的“强制超过功耗墙”改成了要显式开启，第一次测试不开。
- 这台机器是 macOS 15，正好是上游作者测过的版本（15.8.3）；macOS 26 没被上游测过。
- 桥接 kext 把 GPU 的 BAR 映射给用户态进程，安全性不如苹果自己的驱动模型，只适合折腾用的机器。
- 这台机器没有 USB-C，HDMI 接在 1050 上，而路线 B 目前不驱动视频输出。外接屏见 README。
