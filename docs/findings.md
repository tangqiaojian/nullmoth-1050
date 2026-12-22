# 调研发现

基准版本：

- NullMoth：`nullmoth/nvidia-macos-driver`，`main` @ `9b26f256`（2026-12-18）。
- mx250：`iyllyt/mx250-macos-driver`，v2.0.0 @ `b5728705`（2026-11-23）；预编译包 `NVIDIA-MX250-Driver-1.1.0.pkg`（SHA-256 `12d97f4c…535437`）。

标注说明：**已核实** 表示我读了源码、二进制或原始材料；**未核实** 表示是推断或凭记忆，需要上机验证。除了标明“交叉编译通过”的部分，没有任何结论在真机上验证过。

## 1. 这台机器的接口接法（已核实）

- **HDMI 直接接在 1050 上。** 来源是两份 G3 3579 的 EFI 说明（tonyleelyy 写 "HDMI (Directly link to dGPU)"，isoulgh 写“HDMI（连在独显上）”）和 tonyleelyy 的 issue #29。
- **带雷电口的版本可以从雷电口外接显示器**，由核显输出。来源是 isoulgh（macOS 13）和 CalvinXu17（Big Sur，冷启动和热插拔都正常）。
- **这个型号有不带 USB-C 的版本**（tonyleelyy 的 EFI 就是给这种做的）。

## 2. NullMoth 的 Pascal 路径为什么不出画面

### 2.1 架构缺口（已核实）

加速器 NVAccel 在正常路径下靠 7 个内核服务工作。Pascal 路径上一个都没有，这不是某个 bug，是这一半没写。

| NVAccel 需要的服务 | 调用位置 | 正常路径的提供者 | Pascal 路径的现状 |
|---|---|---|---|
| `nvRmHandles`（RM 句柄） | `nvrm-accel.cpp:1929-1965`，经 `fFB` | NVRMFB，`nvrm-fb.cpp:1377` | 没有 `fFB`，日志 "no framebuffer has published yet" |
| `nvGpuVaAlloc/Map/Free`（GPU 地址空间） | `nvrm-accel.cpp:3018-3111`，发给 RM 服务 | `NVRM.cpp:2697-2702` → `nvrm_gpuva.cpp` | `NVRMLegacy.cpp:270` 明确不提供，日志 "RM refused -- no GPU address" |
| `nvAllocVram/nvFreeVram`（显存对象） | `nvrm-accel.cpp:722-729`、`1308-1334`，经 `fFB` | NVRMFB，`nvrm-fb.cpp:1258-1357` | 没有 |
| `nvSurfShareRm`、`nvSurfPageoff`（surface 共享） | `nvrm-accel.cpp:2204-2209` | `NVRM.cpp:2703-2706` → `nvrm_surfshare.cpp` | 没有 |
| surface escape 转发（0xE2/0xE3） | 用户态 → `NVRM.cpp:3180-3197` → NVAccel | NVRM 的 user client | `NVRMLegacyClient::esc`（`692-817`）没有这两个分支 |
| `RM_DUP_OBJECT` 共享 | 用户态 `nvk-macos.patch:11531` | NVRM | `NVRMLegacy.cpp:798-811` 拒绝非本连接创建的源 client |
| 无头判定 | `nvrm-accel.cpp:500-532` | 只跳过 `NVRMNVDAFramebuffer` | 不认识 NVIDIA 旧驱动的 `NVDA` 帧缓冲，会把它当成本卡在显示桌面，于是扣住 `MetalPluginName` |

好消息是 GPU 地址空间这一块可以照搬：`nvrm_gpuva.cpp` 只用了三种 RM 调用（建 `FERMI_VASPACE_A`、分配 `NV50_MEMORY_VIRTUAL`、`MAP_MEMORY_DMA`），而这三个类在 `NVRMLegacy` 的白名单里（`allocParamsSize`，`513-531`）已经放行，对应的 RM 导出函数也已经声明（`NVRMLegacy.cpp:57-71`）。

### 2.2 句柄写回 bug（已核实）

`NVRMLegacyClient::alloc`（`NVRMLegacy.cpp:533-587`）在调用方传 `hObjectNew = 0` 时，RM 内部分配了句柄，但桥接层拿不到，也没写回 `p->hObjectNew`。根 client 那个分支写回了（第 540 行），其他两个分支没有（第 561、583 行）。

结果：用户态 `nvRmApiAlloc` 拿到句柄 0，之后所有 control 都发给了 device 0。这和 #802 报告的“387 RM 查询全部返回 status=0 但输出为空”吻合，#802 也提到他们本地修了 "NvRmAlloc hObjectNew not written back"。

对照：610 开源版的 RM 接口里 `hObjectNew` 是按指针传入的（`rmapi/entry_points.c:217`），所以开源路径没有这个问题。

### 2.3 排除的假设（已核实）

我原本怀疑桥接层用 610 头文件编译、却把参数块交给 387 RM，会有字段错位。逐字段比对后排除：

| 结构体 | 387 年代头文件 | 610.57.04 头文件 | 结论 |
|---|---|---|---|
| `NV_MEMORY_ALLOCATION_PARAMS` | 128 字节 | 128 字节，逐字段相同 | 一致 |
| `NV0080_ALLOC_PARAMETERS` | 56 字节 | 56 字节，逐字段相同 | 一致 |
| `NV_VASPACE_ALLOCATION_PARAMS`（`cl90f1.h`） | | 去注释后与 387 年代完全相同 | 一致 |
| `NV_CHANNEL_ALLOC_PARAMS` | `flags` 在 +20 | `flags` 在 +20，之后多一个 `hHandleVASpace` | 用户态补丁把 `flags` 之后的字段清零，无害 |

387 年代的头文件取自 `mikex86/LibreCuda`（带 Volta 通道类，属于 387–396 年代）；NVIDIA 官网的 387.34 二进制包不含 RM 接口头文件。control 参数块没有逐个核对。

### 2.4 真机现状（已核实，均为他人报告）

- #777（GTX 1060 桌面卡，macOS 26.7.1，12 月 18 日）：内核侧和 legacy NVK 都起来了，NVAccel 启动后 WindowServer 只有灰屏和鼠标。
- #802（MX250 笔记本卡，12 月 20 日）：RM 查询返回空。
- #720（GTX 1060 笔记本卡，macOS 26.7.2，12 月 9 日）：外接屏全黑，WindowServer 每 5 分钟打 8 万行 "Unable to find display pipe"。
- 三个 issue 到 12 月 22 日都没有作者回复。`MAXWELL-PASCAL.md` 标题写着 "not yet run on a card"。

## 3. mx250-macos-driver

### 已核实

- **做法**：守护进程把 NVIDIA FreeBSD x86_64 470.256.02 的 `nv-kernel.o` 原样加载到用户态（低于 2 GiB 的地址空间），自己实现了 RM 需要的 Darwin 系统接口层（`rm_macos/macos_nv_os.c`，89 KB）。底层是 `GP108Bridge.kext`（约 800 行：PCIe、MMIO、锁定用户页、MSI 中断、ACPI `_ON`/`_OFF`）。上面是 Mesa NVK 的 macOS 后端和一个 Metal 拦截层。
- **截图是真的**：macOS 桌面，菜单栏有 MX250 状态项，窗口标题写着 Vulkan 3D 675 FPS 和 Metal 3D 365 FPS。Metal 那张能看到几何体错位，渲染有 bug。
- **代码不按设备 ID 过滤**：kext 的 `IOPCIMatch` 是 `0x000010de&0x0000ffff`，`probe()` 只要求厂商 `0x10de`、基类 `0x03`（`GP108Bridge.cpp:34-57`）；引擎类用 Pascal 通用的 `PASCAL_CHANNEL_GPFIFO_A`、`PASCAL_DMA_COPY_B`、`PASCAL_B`、`PASCAL_COMPUTE_B`；SM 版本写死 61，GP107 也是 61。
- **构建流程不完整**：只有 v1.1（基于 nouveau，只跑基础频率，只带 GP108 固件）有预编译安装包。v2.0 只有源码；`build_macos_driver_pkg.py` 只负责打包，不含编译命令；脚本里留有作者本机路径（`/Users/maple/projects/...`）。
- **作者用 AI 辅助，一天内两次提交。**
- **守护进程依赖的 RM 二进制能从 NVIDIA 官网下到。** 地址是 `https://us.download.nvidia.com/XFree86/FreeBSD-x86_64/470.256.02/NVIDIA-FreeBSD-x86_64-470.256.02.tar.xz`（是 `.tar.xz`），SHA-256 `40d787fa…81f5c`。包里的 `nv-kernel.o` 在 `src/nvidia/` 下，自报 "NVIDIA UNIX x86_64 Kernel Module 470.256.02"，SHA-256 `f1a66929…38a43`，41,624,296 字节。
- **NVIDIA 官方支持列表（包内 `supported-gpus.json`）列有 `0x1C8D "NVIDIA GeForce GTX 1050"` 和 `"GTX 1050 with Max-Q Design"`。**
- **守护进程写死了 MX250 的参数**（`gp108_rmd.c:1073-1089`）：`chipset 0x138`、1 个 GPC、3 个 TPC、2048/1984 MB 显存、名字 "GP108 / NVIDIA GeForce MX250"。NVK 的 macOS 后端原样使用这些值（`nvkmd_macos.c:1119-1145`）。对 GP107 全是错的，移植补丁改成了查询。
- NVK 后端里 `mp_per_tpc = 1`，配合上游报的 3 个 TPC，相当于告诉 NVK 这张 MX250 只有 3 个 SM（实际 6 个）。这可能是上游自己的问题，补丁没有动它。
- **不需要 root**：kext 的 `newUserClient`（`GP108Bridge.cpp:549-565`）没有任何权限检查，任何用户进程都能打开它、映射显卡的 BAR、分配 DMA。上游说 SIP 可以不关，正是这个原因；这也是它只适合折腾用机器的原因。
- **守护进程一启动就强制超过额定功耗墙**（`gp108_rmd.c` 的 `main()`，`0x2080206f` FORCE_EXCEED，注释写着 "Unlock GPU Boost 3.0 VF curve above RATED_TDP"），没有开关。补丁把它改成需要 `GP108_TDP_EXCEED=1`。
- **kext 会把独显在“系统信息”里标成 "NVIDIA GeForce MX250 (2 GB GDDR5)"**（`GP108Bridge.cpp:409-419`），只是属性，不影响功能。
- **kext 找 ACPI 节点用的是通用办法**：读 `acpi-path`、`acpi-device`，再顺着 IO 树向上找上级 PCIe 桥（`GP108Bridge.cpp:60-116`）；作者机器（Honor MagicBook / MateBook）的固定路径 `RP05@1c0004/PXSX@0`、`PEGA@1` 只是找不到时的退路（`81-92`、`321-330`）。
- **作者安装包里的 kext 就是 v2.0.0 源码编出来的。** `Info.plist` 与 v2.0.0 的 `kext/Info.plist` 逐字节相同；二进制是 `MH_KEXT_BUNDLE`，63,992 字节，UUID `d03ece63-3591-3183-9d53-0bf13383b2f1`，符号未剥离；v2.0.0 `kext/GP108Bridge.cpp` 里的 20 条代码字符串和 45 个驱动方法名在二进制里全部找得到。所以这个 kext 可以直接用，那台机器不需要编译器。
- **作者的 EFI 脚本有局限**：`stage_phase1_efi.py` 只认识名字恰好是 `SSDT-dGPU-Off.aml` 的条目；`deploy_phase1_efi.sh` 和安装包的 `postinstall` 都把 EFI 分区写死成 `disk0s1`，`postinstall` 只在 kext 已经存在于 `EFI/OC/Kexts` 时才覆盖它。

### 未核实

- 在 GP107 上是否可用。
- macOS 26 上是否可用（作者只测了 15.8.3）。

## 4. 外接屏

这台机器没有 USB-C，唯一的视频口是接在 1050 上的 HDMI，所以外接屏只能靠 1050。

- 路线 A：HDMI 由 NVIDIA 旧帧缓冲驱动、无加速；只支持 macOS 26，这台机器是 15，装不上；而且在 26 上笔记本外接屏实测是黑的（#720）。
- 路线 B：1050 完全不接显示器，没有显示通路。要做需要另写一整条显示通路（见计划 T4）。
- 现实可行的：Windows 下走 HDMI（原生驱动，2K 120Hz）；macOS 下用 DisplayLink 的 USB 3.0 外接显卡（2K，一般 60Hz，具体型号未核实）。

## 5. 编译验证（2026-12-22，在这台 Windows 上交叉进行）

**工具链**：Zig 0.17.1 自带的 clang（LLVM 22）和 lld，加 macOS 15.5 SDK（取自 `alexey-lysiuk/macos-sdk` 的 `MacOSX15.5.tar.xz`，SHA-256 `5096f730…76332e`）。没有 Apple 的链接器，所以 kext 只能编到目标文件，链不出来。

**结果**（都是零诊断）：

| 对象 | 用的参数 | 结果 |
|---|---|---|
| `kext/GP108Bridge.cpp` | 上游 `KEXT_CXXFLAGS`，含 `-Wall -Wextra -Werror` | 目标文件 372 KB |
| `tools/gp108_probe.cpp` | 上游 `USER_CXXFLAGS`，含 `-Werror` | 链成 macOS x86_64 可执行文件 34 KB |
| `rm_macos/*.c` 共 5 个 | `Makefile.rmd` 的参数 | 全部通过；守护进程链成 104 KB 的可执行文件 |

守护进程的可执行文件结构已核对：页零区 4 KB、程序本体固定在 `0x1000` 起的低地址、`LC_BUILD_VERSION` 为 macOS 15.0 起、依赖的库是系统自带的 IOKit、CoreFoundation、IOSurface、libc++、libSystem。

**这套编译查出来的问题**（都已修）：

1. **移植补丁编译不过。** `gp108_rmd.c` 没有包含 `GP108BridgeShared.h`，`struct GP108DeviceInfo` 只有前向声明，访问字段就是错误。补了一行 include。
2. **芯片号写错。** 我在补丁里把 GP107 写成 `0x162`、把 `0x137` 标成 GP108。nouveau 的 `nvkm/engine/device/base.c` 里 `nv137_chipset` 的名字是 "GP107"、`nv138_chipset` 是 "GP108"，上游探针的 `decodeNvidiaArch`（`gp108_probe.cpp:31-32`）也是这么写的。真机上它会把 1050 报成 GP108。
3. **链接参数缺了关键的一项。** 加载器要把 RM 镜像放在 16 MiB 到 2 GiB 之间的地址（`elf64_rm_loader.c:217-237`），失败时的报错里自己写着 "ensure -Wl,-pagezero_size,0x1000"。macOS 上默认的可执行文件把低 4 GiB 留空禁止映射，没有这个参数守护进程必然在这一步失败。`Makefile.rmd` 补上了 `-no_pie -Wl,-pagezero_size,0x1000`。

**上游 clang 和苹果 clang 的差别**（只影响在这台机器上做检查，不影响 Mac 上的真实构建）：`os/base.h` 等头文件会先被 Zig 自带的 Darwin 头文件抢到；CoreFoundation 的 `CF_ENUM` 前向声明写法苹果 clang 认、上游 clang 不认。测试台里把 SDK 副本的这两处绕开了。

### 仍未核实

- 这些 macOS 程序没有在任何一台 Mac 上运行过。lld 链出来的和 Apple `ld` 链出来的在运行时有没有差别，要上机才知道。`bash run.sh --build` 会换成 Apple 编译器的构建。
- `run.sh` 对 macOS 自带工具的行为有几处假设：PlistBuddy 往数组末尾追加时用“索引等于长度”、`Print` 的输出格式、`plutil -extract … json` 的排版、`diskutil info` 在未挂载时 "Mount Point" 一行写的是 "Not mounted (no file system)"。这些是凭经验写的，没有在真机上核对。脚本里每一处都先改副本、再读回核对，对不上就停下不写入。
- 追加条目那一步另有一条只用 `plutil` 文档化功能的备用路径。

## 6. `run.sh` 的测试台

macOS 的工具这台机器上没有，所以写了替身（`tools/bench/runsh-test/`）：模拟的 PlistBuddy、plutil、diskutil、sudo、探针和守护进程。它们实现的是我对真实工具的理解，所以能验证脚本自己的流程、引号、计数和回读核对，验证不了那些理解本身。

跑过并通过的场景：正常配置；PlistBuddy 拒绝追加；在已改过的配置上重复运行；本来就没有禁用独显的配置；`Kernel → Add` 为空；boot-args 只有 `-wegnoegpu`；用户拒绝时不写入任何东西；部署后文件读回一致；`--restore`；重启后的自动测试和报告。

测试台抓到并修掉的问题：

1. 给 JSON 补逗号的 `sed` 把三段表达式放在一次调用里，`$` 指的是输入的最后一行，逗号一直没加上。改成两步。
2. `exec env 变量=值 程序` 在这个环境里丢输出。改成先 `export` 再 `exec`，并加了“守护进程没有留下输出”的检查。
3. `diskutil info` 未挂载时 "Mount Point" 那行不是空的，脚本会把 "Not mounted (no file system)" 当成挂载路径，于是认为分区上没有 OpenCore。上游作者的脚本用的是同一种解析，按理会有同样的问题。
4. 用 PlistBuddy 的 `Set` 改布尔值，不确定它存的是布尔还是字符串；字符串会让 OpenCore 拒绝整份配置。改成 `plutil -replace -bool`，并用 JSON 读回确认类型。
5. Git Bash 的 `tar` 是 GNU tar，不认 `.zip`，写出来的是未压缩的 tar；PowerShell 的 `Compress-Archive` 在条目名里用反斜杠。两者都会让 Mac 解不开。改成自己写 zip（`tools/make-zip.js`），用 `unzip -t` 和 `tools/zipcheck.js` 各验一遍。
6. 第二次运行脚本时会再备份一次 EFI，而那时配置已经是改过的；`--restore` 取最新备份的话，还原回来的仍是改过的配置。改成：EFI 分区上的原版配置只在第一次部署时写入，`--restore` 优先用它，没有才取用户目录里最早的一份。
7. 作者安装包里带着 macOS 的元数据伴生文件（`._Info.plist` 之类），解包时跟着 kext 一起进了包。kext 现在只取两个文件，组包时禁止任何 `._` 文件。

这些场景固化成了 `tools/bench/runsh-test/run.sh`，每次组包前自动跑一遍。
