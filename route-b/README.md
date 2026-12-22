# route-b：mx250-macos-driver 移植到 GTX 1050

上游：<https://github.com/iyllyt/mx250-macos-driver>，v2.0.0，提交 `b5728705`，作者声明的许可见其 README（主体 MIT）。

## 这个目录里有什么

| 路径 | 内容 |
|---|---|
| `upstream/` | 上游完整源码快照（150 个文件），未改动 |
| `patches/0001-…patch` | 第一个移植补丁，`patch -p1` 套用 |
| `patched/rm_macos/` | 套补丁后的三个文件，供对照 |
| `third_party/nv_rm_freebsd/` | NVIDIA FreeBSD x86_64 470.256.02 驱动包里需要的部分：`nv-kernel.o`、内核接口头文件、官方支持列表。不在 git 里，`bash tools/fetch-nvidia-470.sh` 取回，清单在 `third_party.manifest` |
| `build/Makefile.rmd`、`build/build.sh` | 守护进程和客户端库的构建脚本，上游没有 |

`third_party` 来源：<https://us.download.nvidia.com/XFree86/FreeBSD-x86_64/470.256.02/NVIDIA-FreeBSD-x86_64-470.256.02.tar.xz>

- 整包 SHA-256：`40d787fae82d653893b08afac4e0ec37a88f37154406bfb13d02bfc986881f5c`
- `nv-kernel.o` SHA-256：`f1a669292097e62ae6255cf5a62b5068cd5fe8a4157e5d0c38852d57d5038a43`，41.6 MB，自报 "NVIDIA UNIX x86_64 Kernel Module 470.256.02"
- 许可：NVIDIA 驱动许可。这个目录里没有保存 NVIDIA 的许可文本，只留了需要的文件；`doc/supported-gpus-LICENSE.txt` 是官方支持列表自带的许可说明。二进制没有改动，只随测试包交给机器的主人自己使用，不对外再分发。

## 补丁做了什么

上游守护进程 `rm_macos/gp108_rmd.c` 把 MX250 的参数写死了：`chipset 0x138`、1 个 GPC、3 个 TPC、2048 MB 显存、名字 "GP108 / NVIDIA GeForce MX250"。GTX 1050 是 GP107，这些值全不对。

补丁把这一段换成向硬件查询，拒绝的查询保留原值：

| 字段 | 来源 |
|---|---|
| 芯片型号、PCI 功能号、修订号 | 桥接 kext 读到的 `PMC_BOOT_0` 等寄存器 |
| GPC 数、TPC 数 | RM 的 GPC/TPC 掩码；退到 GR 信息里的 GPC 数；再退到按设备 ID 查表（GTX 1050 是 5，1050 Ti 是 6） |
| 显存 | 桥接层读到的容量带；退到 RM 的堆大小查询 |
| 设备名 | RM 自己的名字表 |

启动时会打一行 `[gp108-rmd] chip: …`，把查到的值全部列出来。

为了给守护进程一个读桥接层信息的入口，另外加了 3 行：`macos_nv_os.c` 里一个函数，`gp108_rm_host.h` 里一行声明。

补丁还改了一处和显卡型号无关的行为：上游一启动就无条件强制显卡超过额定功耗墙（`main()` 里的 FORCE_EXCEED）。补丁之后要设了 `GP108_TDP_EXCEED=1` 才做，第一次在没人测过的笔记本上跑就不开。

## 状态

- 补丁能干净地套在上游 `b5728705` 上（每次组包都会重新套一遍并核对）。
- 带补丁的 5 个源文件用 macOS 15.5 SDK 在 Windows 上交叉编译，零诊断；守护进程链成了 macOS 可执行文件。见 `../tools/bench/README.md`。
- **没有在真机上跑过。**
- 没有改动 `mesa_macos/`、`nvkm_macos/`、`kext/`。kext 本来就不按设备 ID 过滤。
- `build/Makefile.rmd` 里 `-no_pie -Wl,-pagezero_size,0x1000` 是必需的：加载器要把 RM 镜像放在 2 GiB 以下，macOS 默认把低 4 GiB 留空。用 Apple 的 `ld` 链接这一步没有验证过。
- `build/build.sh` 是给“拿到一份上游检出、想打补丁再编译”用的；给那台机器用的包已经带了打好补丁的 `src/`，不需要它。
