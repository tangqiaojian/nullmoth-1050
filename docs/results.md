# 怎么读报告

报告包是 `gp1050-report-日期.zip`，先看里面的 `SUMMARY.txt`。下面按顺序列出每一行的含义和期望值。所有“期望”都是按 NVIDIA 文档和上游源码推出来的，没有任何一项在 GTX 1050 上被真正观察到过。

## system.txt

| 行 | 期望 | 说明 |
|---|---|---|
| `macOS:` | 15.x | 守护进程和探针是按最低 15.0 编译的 |
| `arch:` | x86_64 | |
| `bridge kext loaded (kmutil):` | 1 | 0 表示 kext 没加载，看 `kernel-log.txt` 里 kext 的 `probe:` 行 |
| `bridge service in ioreg:` | 至少 1 | 0 表示 kext 加载了但没有匹配到显卡，见下面“kext 没匹配到显卡” |
| `NVIDIA PCI devices known to macOS:` | 有 `10de` | 完全没有说明独显被固件或 SSDT 禁用了 |
| `csrutil:` | 任意 | SIP 开着也能用，记录下来只为排查 |
| `boot-args (nvram):` | 不含 `-wegnoegpu` | 还有的话说明 OpenCore 用的是另一份 NVRAM 设置 |
| `OpenCore version:` | 有值 | 记录下来 |

## probe-2-power-on.txt（T0）

| 行 | 期望 | 不符时说明什么 |
|---|---|---|
| `PCI ID` | `10de:1c8d`（1050）或 `10de:1c8c`（1050 Ti） | 别的值说明 kext 挂到了其他 NVIDIA 设备上 |
| `ACPI Path` | 一条 `IOACPIPlane:/_SB/...` 路径 | `<unknown>` 说明 kext 没找到显卡的 ACPI 节点，供电控制会失败 |
| `Power State` | `D0 (Powered ON)` | `D3cold` 且 `PowerOn result` 非 0：这台机器的 `_ON` 做法和上游不同 |
| `PMC_BOOT_0` | `0x137xxxxx` | 高 9 位是 `0x137` 才是 GP107。探针自己的名字表把 0x137 标成 GP107，但它会写成 "MX250"，那是探针的标题写死的 |
| `VRAM Strap` | 2048 或 4096 | 0 或异常值说明 BAR0 映射不对 |
| `BAR0 (MMIO)` | 16 MB | GP107 的 BAR 布局可能和 GP108 不同 |
| `BAR1 (VRAM)` | 256 MB 或更大 | NVK 用它做显存窗口 |
| `VBIOS` | 非 0 字节，来源是 `ACPI _ROM` 或 `BAR0` | `None` 的话 RM 起不来 |
| `[1]` 到 `[3]` | 每个 `[PASS]` | 对应 BAR0 映射与计时器、DMA 分配、页锁定 |
| `PowerOn result` | `0x0` | 非 0 是内核返回码 |

T0 通过的条件是三个 `[PASS]` 都在、没有 `[FAIL]`、拿到了 VBIOS。不满足时脚本不会做 T1。

## rmd.log（T1）

| 片段 | 期望 | 说明 |
|---|---|---|
| `[gp108-rm] VBIOS ready:` | 有字节数 | 没有的话看前面的 `WARNING: VBIOS image not found` |
| `[gp108-rm] SUCCESS! rm_init_adapter() completed` | 出现 | RM 认了这张卡。没有的话看它前面最后一行报错 |
| `[gp108-rmd] RATED_TDP FORCE_EXCEED: st=0xffffffff (skipped...)` | 就是这样 | 补丁把“超过额定功耗墙”改成了要显式开启，第一次测试不开 |
| `[gp108-rmd] chip: PMC_BOOT_0 0x… -> GP107 (chipset 0x137), GPC mask 0x… -> 3 GPC, 5 TPC` | GP107、3、5 | 这一行是移植补丁打的。显示 GP108 或 1 GPC 3 TPC 说明向 RM 的查询被拒且查表没命中；1050 Ti 是 6 个 TPC |
| `VRAM 4096 MB` 或 `2048 MB` | 和显卡实际一致 | |
| `"NVIDIA GeForce GTX 1050"` | 实际型号 | |
| `Ready on /tmp/gp108_rmd.sock` | 出现，两个频率不为 0 | |
| `Clean shutdown complete.` | 出现 | 没有的话守护进程是被强杀的，看它停在哪儿 |

## 如果机器卡死或重启

这是 RM 在用户态直接碰硬件时出错。重启后系统里没有任何残留，运行 `bash run.sh --restore` 可以把 EFI 也还原。把重启前屏幕上最后几行抄下来。

## kext 没匹配到显卡

`kernel-log.txt` 里 kext 的 `probe:` 行会说原因：

- `skipping non-display NVIDIA function`：它看到的是 HDMI 音频之类的设备，说明显卡本体没出现在 PCI 树里。
- 什么都没有：kext 没加载到匹配阶段，看 `Kernel → Add` 是否生效、`MinKernel`/`MaxKernel` 是否被别的东西占用。
