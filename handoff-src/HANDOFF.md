# 交接说明：GTX 1050（GP107）黑苹果驱动实验

写给在这台黑苹果上工作的 AI 助手。机器的主人在场，负责输入密码、回答“是/否”和重启。

## 0. 先读这十条

1. 目标是让一台 Dell G3 3579 笔记本（GTX 1050 Mobile，macOS 15）里的 1050 在 macOS 里真正能用；最终想要的是接在 1050 上的 HDMI 外接屏。
2. 这个包是第一步的地基：让 macOS 看见这张显卡（T0），并测试 NVIDIA 的资源管理器能不能在它上面启动（T1）。它不是能用的驱动，不产生画面，不加速任何程序。
3. **还没有任何一行代码在这张显卡上运行过。** 包里的脚本和两个预编译程序也没有在任何一台 Mac 上运行过。它们是在 Windows 上写、编译和测试的。
4. 第 3 节把“核实过的”“交叉编译验证过的”“仍是假设的”分开列了。把假设当假设。
5. 第一次运行会改 EFI 分区：加一个 kext、改 OpenCore 的 config.plist。脚本会先备份，原版配置留两份，其中一份就在 EFI 分区上。
6. T1 是第一次真正初始化显卡，有卡死或重启的可能。重启后系统里没有残留。
7. 改 EFI、重启、做 T1 之前，都先问机器的主人。
8. 脚本打印“停下了：……”时，是它对 macOS 工具的某个假设和真机不符。它这时没有写入任何东西。查清原因，修 `kit/run.sh`，并记下改了什么。
9. 每一步都保留完整输出。做完或者卡住，都按第 10 节的格式打一个结果包。
10. 不要越过去做 T2 以后的事，除非 T0 和 T1 都通过、而且结果已经带回给 Windows 那边看过。读资料、做分析不受限制。

## 1. 背景

| | |
|---|---|
| 机器 | Dell G3 3579。i5-8300H + UHD 630（核显），GTX 1050 Mobile `10de:1c8d`（独显，焊在主板上）。macOS 15。 |
| 接口 | 只有 USB-A，没有 USB-C/雷电。内屏接在核显上，HDMI 接在独显上。所以外接屏只能靠 1050。 |
| 为什么难 | 1050 是 Pascal 架构。NVIDIA 从 20 系（Turing）起才把内核驱动开源，Pascal 的资源管理器是闭源二进制。 |
| 采用的办法 | 来自 `iyllyt/mx250-macos-driver` v2.0.0：把 NVIDIA FreeBSD 470.256.02 的闭源 RM（`nv-kernel.o`）原样加载到用户态，由一个一千四百行的桥接 kext 提供 PCIe、MMIO、DMA、中断、供电。作者在一张 MX250（GP108）上跑通了 Vulkan 和逐应用的 Metal。1050 是 GP107，同一代架构，同一代 SM（6.1）。 |
| 没采用的办法 | `nullmoth/nvidia-macos-driver`：支持 20 系及以后；它的 Pascal 路线只支持 macOS 26，这台机器是 15。它的源码放在 `reference/` 里，后面的阶段会用到。 |

分阶段：

| 阶段 | 内容 | 状态 |
|---|---|---|
| T0 | 桥接 kext 在 1050 上起来：映射 BAR、读显卡信息、拿 VBIOS、控制供电 | 这个包要做的 |
| T1 | 守护进程加载 NVIDIA RM 并初始化显卡 | 这个包要做的 |
| T2 | Mesa NVK 在 1050 上出第一帧 | 未开始，入口见第 9 节 |
| T3 | Metal 拦截层 | 未开始 |
| T4 | 让 1050 自己输出视频，点亮 HDMI | 未开始，没人在 Pascal 上做过 |

## 2. 包里有什么

```
gp1050-handoff/
  HANDOFF.md          本文件
  README.txt          给人看的简短说明
  SHA256SUMS.txt      所有文件的校验值
  kit/                可运行的部分，自己带一份说明（kit/README.txt）
    run.sh            一条命令做完 T0 和 T1 的部署、测试、报告
    prebuilt/
      GP108Bridge.kext          桥接 kext，上游作者编译的
      gp108-probe               测试工具，在 Windows 上交叉编译
      gp108-rmd                 守护进程，带 1050 的移植补丁，在 Windows 上交叉编译
      ORIGIN.txt                这三个的来历和校验值
    nvidia-470/                  NVIDIA FreeBSD 470.256.02 驱动包里需要的部分：src/nvidia/nv-kernel.o（RM，41.6 MB）、
                                src/nvidia-modeset/nv-modeset-kernel.o（显示模块，T4 用）、内核接口头文件、官方支持列表
    src/                        mx250-macos-driver v2.0.0 的完整源码，已打移植补丁
    build/Makefile.rmd          守护进程的 Makefile（上游没有）
    patches/0001-….patch        移植补丁
    docs/findings.md            调研发现，带源码位置
    docs/plan.md                分阶段计划
    docs/results.md             怎么读报告的每一行
  reference/          只读的参考资料，来历和校验值在 reference/SOURCES.txt
    nullmoth-nvidia-macos-driver-9b26f256.tar.gz        NullMoth 驱动源码（GPL-3.0）。解开后目录名是 nvidia-macos-driver-main
    nvidia-open-gpu-kernel-modules-610.57.04.tar.gz     NVIDIA 开源内核驱动（MIT/GPL-2.0）。能读到的唯一一份 RM 源码，是 610 版，不是 470
    mx250-macos-driver-v2.0.0-b5728705.tar.gz           mx250 上游的原版源码，没打补丁
    NVIDIA-MX250-Driver-1.1.0.pkg                       上游作者的预编译安装包。kit 里的 kext 取自它，里面还有别的东西，见第 9 节
    nullmoth-issues/                                    NullMoth 项目里三份和 Pascal 有关的 issue 记录
  dev/                这个包是怎么做出来的（Windows 一侧）
    kit-src/run.sh、README.txt                 Windows 那边手里的原件，用来和改过的版本做 diff
    tools/                                     组包脚本、zip 生成与校验、交叉编译环境（bench/）、run.sh 的回归测试
    route-b/                                   移植补丁的说明、补丁后的三个源文件、Makefile
    docs/                                      和 kit/docs 相同的三份文档
    upstream/nullmoth-legacyrm-findings.md     写给 NullMoth 的问题草稿，没有发出去
```

先确认包是完整的：

```sh
cd ~/gp1050-handoff
shasum -a 256 -c SHA256SUMS.txt | grep -v ': OK$'      # 没有输出就是完整
xattr -cr .                                          # 浏览器或聊天软件传过来的文件带隔离属性，先去掉
```

把包放在一个纯英文、没有空格的路径下，比如 `~/gp1050-handoff`。

`dev/tools/bench/` 里的脚本只能在 Windows 的 Git Bash 下运行，在这台 Mac 上只是留档。

### 如果你是从 GitHub 克隆开始的，而不是拿到了交接包

仓库是 <https://github.com/tangqiaojian/nullmoth-1050>。克隆下来就有这份文档、脚本、补丁和 `docs/` 里的三份说明，但没有组好的 `kit/`，也没有 `reference/` 和 `dev/`。在仓库目录里：

```sh
bash tools/fetch-nvidia-470.sh          # NVIDIA 的文件从 NVIDIA 自己的站点下载并核对
bash tools/assemble-kit.sh              # 组出 kit/gp1050-kit：和交接包里的 kit/ 相同，只少两个交叉编译的程序
bash kit/gp1050-kit/run.sh --build      # 在这台 Mac 上把它们和 kext 编出来（需要 Xcode 命令行工具）
```

之后从第 4 节第 1 步继续，那里说的 `kit/` 就是 `kit/gp1050-kit`。这三条命令都没有在 Mac 上验证过。`reference/` 里的参考资料都写在公开地址上，第 9 节要用到时再下载，地址和校验值在仓库根目录的 `DOWNLOADS.md`。

## 3. 事实、推断、假设

### 3.1 已核实

读源码、二进制或原始材料确认的。路径相对 `kit/`，行号是打过补丁后的。

| # | 事实 | 证据 |
|---|---|---|
| F1 | NVIDIA 官方支持列表里有 `0x1C8D "NVIDIA GeForce GTX 1050"` | `nvidia-470/doc/supported-gpus.json` |
| F2 | 上游 kext 不按设备 ID 过滤，只要求厂商 `0x10de`、PCI 基类 `0x03` | `src/kext/GP108Bridge.cpp:34-57`；`src/kext/Info.plist` 的 `IOPCIMatch` |
| F3 | 预编译的 kext 就是 v2.0.0 源码编出来的 | `Info.plist` 与 `src/kext/Info.plist` 逐字节相同。源码里 22 条长度不小于 5 的字符串字面量有 20 条在二进制里，不在的两条是 `#include` 的文件名和 `visibility("default")` 属性，本来就不会进二进制；45 个驱动方法名全部在。核对脚本在 `dev/tools/bench/kextcmp.js` |
| F4 | 上游守护进程把 MX250 的参数写死了（芯片 0x138、1 个 GPC、3 个 TPC、2 GB）。移植补丁改成向硬件查询，查不到时按 PCI 设备 ID 查表（`1c8d` 是 5 个 TPC，`1c8c` 是 6 个） | 原版 `rm_macos/gp108_rmd.c:1073-1089`（见 `dev/route-b/README.md`）；现在 `src/rm_macos/gp108_rmd.c:1075` 的 `fill_hw_info()`，查表在 `:1060-1070` |
| F5 | 芯片号取 `PMC_BOOT_0` 的第 28:20 位：GP107 是 `0x137`，GP108 是 `0x138` | 探针 `decodeNvidiaArch`，`src/tools/gp108_probe.cpp:24-35`；nouveau 的 `nvkm/engine/device/base.c` |
| F6 | 加载器要先在低地址留出一块 64 MiB 的地址空间：从 256 MiB 起每次挪 128 MiB 去试，结果落在 16 MiB 到 2 GiB 之间才接受，否则直接失败。macOS 默认的可执行文件把低 4 GiB 挡住，所以守护进程必须用小的页零区链接 | `src/rm_macos/elf64_rm_loader.c:198-238`，失败信息里自己写着 `-Wl,-pagezero_size,0x1000` |
| F7 | kext 的用户客户端没有权限检查，探针和守护进程不需要 root | `src/kext/GP108Bridge.cpp:549-571` |
| F8 | 上游守护进程一启动就无条件强制显卡超过额定功耗墙。补丁之后要设 `GP108_TDP_EXCEED=1` 才做 | `src/rm_macos/gp108_rmd.c:1216-1224` |
| F9 | 守护进程的第一个参数是 `nv-kernel.o` 的路径；不带参数时它去找 `~/Library/Application Support/NVIDIA-GP108/firmware/nv-kernel.o` 等上游安装包装的位置。`GP108_IDLE_OFF_SEC` 是没有客户端时多少秒自动退出（默认 60）。套接字在 `/tmp/gp108_rmd.sock` | `gp108_rmd.c:97`、`:1163-1179` |
| F10 | VBIOS 先从 kext 读：显卡自己的 ACPI `_ROM`、上级 PCIe 桥的 `_ROM`、作者机器上的一个兄弟节点，最后是 BAR0 里的 PROM 影子和 PRAMIN。都读不到才去读文件 | `src/rm_macos/macos_nv_os.c:1788` 的 `load_vbios_image()`；kext 一侧 `src/kext/GP108Bridge.cpp:201-331` |
| F11 | kext 用通用办法找显卡的 ACPI 节点，作者机器（Honor MagicBook / MateBook）的固定路径只是退路 | `src/kext/GP108Bridge.cpp:60-116`，退路在 `:81-93` 和 `:321-329` |
| F12 | kext 启动时把独显藏起来不让 WindowServer 碰：`IOName` 设成 `#display`、`class-code` 设成 `0xffffffff`。还把型号标成 "NVIDIA GeForce MX250 (2 GB GDDR5)"、显存标成 2048 MB。都只是属性，不影响功能，但读 `ioreg` 时要知道 | `src/kext/GP108Bridge.cpp:405-420` |
| F13 | NullMoth 的 Pascal 路线：没有任何一张卡跑出加速；三个真机 issue 到 12 月 22 日无人回复；只支持 macOS 26 | `reference/nullmoth-issues/`；`kit/docs/findings.md` §2 |
| F14 | 上游的 Mesa 补丁能干净地套在官方 Mesa 26.3.1 发行包上（试套过，20 个文件都匹配） | `src/patches/mesa-26.3.1-macos-nvk.patch`；下载地址见第 9 节 |
| F15 | 上游作者自己的 EFI 脚本有局限：只认名字恰好是 `SSDT-dGPU-Off.aml` 的条目，部署脚本里 EFI 分区写死成 `disk0s1`。所以这个包自己写了 `run.sh` | `src/tools/stage_phase1_efi.py:36`；`src/tools/build_macos_driver_pkg.py:257-269` |

### 3.2 交叉编译验证过的

在 Windows 上，用 Zig 0.17.1 自带的 clang（LLVM 22）和 lld，对着 macOS 15.5 SDK。确切参数在 `dev/tools/bench/xb.sh`。

- `src/kext/GP108Bridge.cpp` 用上游 Makefile 的参数（含 `-Wall -Wextra -Werror`）编译，零诊断，得到目标文件。**kext 只能编到这一步**：链成内核扩展要 Apple 的链接器。
- `src/tools/gp108_probe.cpp` 同样零诊断，链成了 macOS x86_64 可执行文件。
- `src/rm_macos/` 的 5 个 C 源文件用 `build/Makefile.rmd` 的参数编译，零诊断（守护进程 3 个，NVK 客户端库 1 个，`rm_boot_test.c` 1 个）。守护进程由前 3 个链成了 macOS x86_64 可执行文件。

两个可执行文件的结构检查过：x86_64；最低系统 15.0；守护进程的页零区是 4 KB、程序本体在 `0x1000` 起的低地址（F6 要求的布局）；依赖的库都是系统自带的。

交叉编译这一步查出并修了三个只会在真机暴露的错误：补丁少一行 `include`（编译不过）；补丁把 GP107 的芯片号写错（会把 1050 报成 GP108）；`Makefile.rmd` 缺页零区的链接参数（守护进程必然启动失败）。

**这些程序没有在 Mac 上运行过。** 它们是 lld 链的，不是 Apple 的 `ld`。`bash kit/run.sh --build` 会换成这台 Mac 自己编译的版本（第 7 节）。

### 3.3 仍是假设的

`kit/run.sh` 对 macOS 自带工具的行为有下面这些假设。它们是凭经验写的，只在替身上验证过。脚本里每一处都先改副本、再读回核对，对不上就停下、不写入。

| # | 位置（`run.sh` 里的函数） | 假设 | 不符时的表现 | 用真实工具验证 |
|---|---|---|---|---|
| A1 | 全文件 | 能在 macOS 自带的 bash 3.2 下运行。逐项排查过，没有用到 bash 4 以后的写法，但没有在 3.2 下运行过 | 语法错误或命令报错 | `bash --version`；报错时记下行号 |
| A2 | `esp_partitions` | `diskutil list` 里 EFI 分区那一行以 `diskXsY` 结尾 | 明明有 EFI 分区却说找不到 | `diskutil list \| grep EFI` |
| A3 | `mount_point_of` | `diskutil info X` 在已挂载时给出 `Mount Point: <路径>`，未挂载时写的是 "Not mounted …" | 把没挂载的分区当成已挂载，找不到 OpenCore | `diskutil info disk0s1 \| grep -i "Mount Point"`（挂载前后各看一次） |
| A4 | `find_oc_esp` | 不用 sudo 就能 `diskutil mount readOnly <EFI 分区>`；OpenCore 的配置在 `<ESP>/EFI/OC/config.plist` | 找不到带 OpenCore 的 EFI 分区 | 手工 `diskutil mount diskXsY`，看要不要密码、目录里有什么 |
| A5 | `pbdicts` | `PlistBuddy -c "Print :Kernel:Add"` 每个元素打印一行 `Dict {` | “读不到 Kernel -> Add 的条目”或“两种方法数出来不一样” | `/usr/libexec/PlistBuddy -c "Print :Kernel:Add" 某份config.plist \| head -20` |
| A6 | `add_kext_entry` | `PlistBuddy -c "Add :Kernel:Add:<n> dict"` 在 n 等于数组长度时追加；`plutil -insert Kernel.Add.<n>.<键> -string\|-bool` 会创建键 | 走备用路径；备用路径的假设是 A7 | 在一份 config.plist 的**副本**上试，看结果 |
| A7 | `add_kext_entry` 备用路径 | `plutil -extract Kernel.Add json -o -` 输出多行 JSON，最后一行是 `]`；`plutil -replace Kernel.Add -json` 接受同样的文本 | “plutil 替换 Kernel -> Add 失败” | 同上 |
| A8 | `prepare_config` | `plutil -replace ACPI.Add.<i>.Enabled -bool false` 写入布尔值，读回的 JSON 是 `false` | “Enabled 读回来不是布尔值 false” | 同上 |
| A9 | `prepare_config` | `Print :NVRAM:Add` 把嵌套字典打印成 `键 = Dict {`。只影响非标准的键；标准键总会被尝试 | boot-args 里的 `-wegnoegpu` 没被去掉，脚本会因此停下 | `grep -c wegnoegpu` |
| A10 | 主流程 | 两个预编译程序能被 dyld 加载 | 退出码不是 0/1，或提示 `dyld`、`Killed` | 直接运行 `prebuilt/gp108-probe`；`otool -L`、`vtool -show-build` |
| A11 | `tests` | `log show --last 3h --predicate 'process == "kernel"' --style compact` 能在可接受的时间内跑完 | 慢 | 先单独跑一次看耗时 |
| A12 | `ask` | 标准输入是终端。不是终端时读不到回答，等于回答“否” | 不改 EFI | 必须在真的“终端”窗口里跑 |

除了 A1 到 A12，还有三个只能上机回答的问题：

- U1：这个 kext 在 GP107 上能不能正常工作（BAR 布局、供电、VBIOS）。
- U2：470 的 RM 在 GP107 上能不能初始化成功。
- U3：用 Apple 的 `ld` 链接带 `-no_pie -pagezero_size` 的守护进程是否顺利（第 7 节）。

## 4. 实验步骤

“人”表示要在真的“终端”窗口里由机器主人操作，因为要输密码或回答问题。“AI”表示你可以自己跑。

### 第 0 步：环境核对（AI，只读）

把这些命令的输出原样存进一个文件，结果包里要带上：

```sh
sw_vers; uname -m; uname -r
csrutil status
nvram boot-args
nvram 4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102:opencore-version
bash --version | head -1
xcode-select -p 2>&1
diskutil list
ioreg -l -w0 -p IOService | grep -i -B4 -A16 '"vendor-id" = <10de'
system_profiler SPHardwareDataType SPDisplaysDataType 2>/dev/null | grep -v "Serial Number\|UDID\|UUID"
```

- `uname -m` 不是 `x86_64`：停下，这台机器不是这个包的目标。
- macOS 版本低于 15.0：预编译程序要求最低 15.0，需要 `--build` 自己编译。
- 最后那条 `ioreg` 现在多半什么都查不到，因为独显多半被 `-wegnoegpu` 或某个 SSDT 禁着。这是正常的，记下来就行。

### 第 1 步：把 kext 放进 OpenCore（人）

```sh
cd ~/gp1050-handoff/kit
bash run.sh
```

它会：检查预编译的探针能不能运行；找 OpenCore 的 EFI 分区；把整个 EFI 备份到 `~/gp1050-backup-<时间>/`；在副本上改 `config.plist`（登记 kext、关掉给独显断电的 SSDT、去掉 `-wegnoegpu`，每一步读回核对）；问“现在改 EFI 吗？”。

- 回答 `y` 并输入管理员密码才会写入。写入后原版配置会同时留在 EFI 分区上：`EFI/OC/config.gp1050-backup.plist`。
- 看到“停下了：……”：脚本没有写入任何东西。到第 6 节找对应的现象。

### 第 2 步：重启（人）

### 第 3 步：T0，只测桥接 kext（AI 可以跑，不需要 root，不碰 EFI）

```sh
cd ~/gp1050-handoff/kit
bash run.sh --test --no-t1
```

`--no-t1` 表示 T0 做完就停，不启动 NVIDIA RM。桌面上会出现 `gp1050-report-<时间>.zip`。

### 第 4 步：判读 T0（AI）

看报告里的 `SUMMARY.txt` 和 `probe-2-power-on.txt`，逐行对照 `kit/docs/results.md`。全过的条件：

1. `PCI ID` 是 `10de:1c8d`（或 `10de:1c8c`），`PMC_BOOT_0` 是 `0x137xxxxx`。
2. `Power State` 是 `D0 (Powered ON)`。
3. `VBIOS` 非 0 字节。
4. `[1]`、`[2]`、`[3]` 三段各一个 `[PASS]`，没有 `[FAIL]`。

脚本的“T0 通过”只看后三条，**不看第 1 条**。PCI ID 和芯片号要你自己看。

不过就到第 6 节查。把结论告诉机器主人。

### 第 5 步：T1，加载 NVIDIA RM（先问机器主人）

确认三件事之后再跑：T0 全过；手头的东西都存好了；机器主人知道可能会卡死或重启。

```sh
cd ~/gp1050-handoff/kit
bash run.sh --test
```

它会重跑一遍 T0（很快），然后启动守护进程。守护进程在没有客户端时 40 秒后自己退出；脚本最多等 100 秒，之后先发中断，再过 15 秒强杀。期望：`rmd.log` 里有 `rm_init_adapter() completed`，有一行 `[gp108-rmd] chip: PMC_BOOT_0 0x… -> GP107 (chipset 0x137), GPC mask 0x… -> 3 GPC, 5 TPC`，最后有 `Ready on /tmp/gp108_rmd.sock`。

卡死或重启之后：不要再自动重跑 T1。先跑 `bash run.sh --test --no-t1` 确认机器状态正常，把重启前最后看到的东西记下来，回报。

### 第 6 步：回报（AI）

按第 10 节打结果包，交给机器主人带回。

## 5. 判读速查

完整版在 `kit/docs/results.md`。

| 看到什么 | 意思 |
|---|---|
| `bridge kext loaded (kmutil): 1`，`bridge service in ioreg:` 非 0 | kext 加载并匹配到了显卡 |
| `bridge kext loaded` 是 1，`bridge service in ioreg` 是 0 | kext 加载了，但没匹配到显卡 |
| `ioreg` 里这块设备的 `class-code` 是 `<ffffffff>`、`IOName` 是 `"#display"` | 正常，kext 故意的（F12） |
| `PCI ID` 不是 `10de:1c8d` / `1c8c` | kext 挂到了别的 NVIDIA 设备上（比如 HDMI 音频） |
| `PMC_BOOT_0` 高位 `0x137` | 确实是 GP107 |
| `ACPI Path` 是 `<unknown>` | kext 没找到 ACPI 节点，供电控制会失败 |
| `Power State` 是 `D3cold (Powered OFF)` | 没上电。看 `PowerOn result` |
| `VBIOS: 0 bytes (Source: None)` | RM 起不来 |
| `VRAM Strap` 是 0 或离谱的数 | BAR0 映射不对 |
| `RATED_TDP FORCE_EXCEED: st=0xffffffff (skipped…)` | 正常，补丁故意跳过的 |
| `[gp108-rmd] chip:` 那行显示 `GP108` 或 `1 GPC, 3 TPC` | 向 RM 的查询被拒，而且查表也没命中 |
| `Failed to reserve 64 MiB in <2 GiB VA space` | 可执行文件的页零区太大。预编译版不该出现；自己编译的见第 7 节 |

探针的标题栏写着 "NVIDIA GP108 (MX250)"，那是上游写死的文字，不用管。

## 6. 出问题时按现象查

| 现象 | 先看什么 | 可能的原因和下一步 |
|---|---|---|
| 预编译的探针跑不起来，提示 `dyld`、`Killed`、`Bad CPU type` | 终端输出；`otool -L kit/prebuilt/gp108-probe`；`vtool -show-build kit/prebuilt/gp108-probe` | 先 `xattr -cr` 整个包再试。还不行就是 lld 链接的二进制在这台机器上不被接受，用 `bash kit/run.sh --build` 换成 Apple 工具链编的。把输出带回来 |
| “找不到带 OpenCore 的 EFI 分区” | `diskutil list`；手工 `diskutil mount diskXsY` 后看有没有 `EFI/OC/config.plist` | A2 到 A4 里有一条不符。把真实的输出抄下来，修 `esp_partitions`、`mount_point_of` 或 `find_oc_esp` |
| “config.plist 里读不到 Kernel -> Add 的条目” | `PlistBuddy -c "Print :Kernel:Add" <config.plist副本>` 的真实输出 | A5 不符。按真实输出改 `pbdicts` 的匹配 |
| “PlistBuddy 不肯追加”之后又“plutil 替换 … 失败” | `plutil -extract Kernel.Add json -o - <副本>` 的真实输出；报告目录里的 `kadd.json`、`kadd-new.json` | A6 和 A7 都不符。可以手工加这一项：`Arch x86_64`、`BundlePath GP108Bridge.kext`、`Enabled true`、`ExecutablePath Contents/MacOS/GP108Bridge`、`MaxKernel` 空、`MinKernel` 空、`PlistPath Contents/Info.plist`。类型要和文件里其他条目一致 |
| “config.plist 里还留着 -wegnoegpu” | `grep -n wegnoegpu` 那份副本 | boot-args 藏在非标准的键里（A9）。手工去掉 |
| 改完重启，`bridge kext loaded` 是 0 | `log show --last boot --predicate 'process == "kernel"' --style compact \| grep -i -E "GP108\|maple"`；`ioreg -l -w0 \| grep -i GP108Bridge` | `Kernel -> Add` 没生效（顺序、被 `Kernel -> Block` 挡住、`MinKernel`/`MaxKernel`），或者 OpenCore 版本的配置格式不同。挂上 EFI 分区核对 config.plist 里的那一项 |
| kext 加载了，但没有匹配到显卡 | 同上的内核日志，找 `probe:` 行；`ioreg -l -w0 -p IOService \| grep -i -B6 -A10 '10de'` | 显卡不在 PCI 树里：`-wegnoegpu` 还在起作用（看 `nvram boot-args`），或者被别的 SSDT 禁了。报告里的 `hw/acpi_raw/` 有这台机器的 DSDT 和 SSDT，可以分析是哪一个 |
| `PowerOn result` 非 0，或 `ACPI Path` 是 `<unknown>` | `probe-1-acpi.txt`、`hw/acpi_raw/DSDT.aml`；`GP108Bridge.cpp:701` 的 `powerControl()` | 这台机器的独显供电和上游不同。先把现象和 DSDT 相关片段带回来，不要硬改着试 |
| `VRAM Strap` 是 0，或 BAR 大小离谱 | `probe-2-power-on.txt` 里 `BAR0`、`BAR1`、`BAR3` 三行 | GP107 的 BAR 布局可能和 GP108 不同。带回来 |
| `VBIOS: 0 bytes (Source: None)` | 同上；`extractVBIOS()`（`GP108Bridge.cpp:304`） | 这台机器的 ACPI 没有 `_ROM`，PROM 和 PRAMIN 也读不到。带回来 |
| T1：`Failed to bootstrap NVIDIA RM!` | `rmd.log` 最后 20 行 | 看 RM 停在哪一步。`Failed to reserve 64 MiB` 是页零区问题；`VBIOS image not found` 是 VBIOS 问题；其他错误码带回来 |
| T1：机器卡死或重启 | 重启后的 `log show --last boot` 和重启前的日志 | 不要自动重跑。带回来 |
| 脚本本身报 bash 语法错 | 报错的行号 | A1。把那一行抄下来，改成 bash 3.2 能懂的写法，并记进改动清单 |

改了 `kit/run.sh` 的话：`diff -u dev/kit-src/run.sh kit/run.sh > run.sh.diff`，放进结果包，并写清每处改动的理由。

## 7. 在这台 Mac 上重新编译

需要 Xcode 命令行工具。没有的话先 `xcode-select --install`。

一条命令：`bash kit/run.sh --build`。它用 Apple 的编译器和链接器编 kext、探针、守护进程，放进 `kit/built/`，这次和以后都用它们。编译输出写在报告目录的 `run.log` 里。

手工编：

```sh
cd ~/gp1050-handoff/kit/src
make                                                        # 上游的 Makefile：build/GP108Bridge.kext 和 build/gp108-probe
make -f ../build/Makefile.rmd NVFW=../nvidia-470            # build-rmd/gp108-rmd 和 build-rmd/libgp108_rm_bridge.a
```

要知道的几件事：

- 上游 Makefile 带着 `-Werror`。这台机器的 Xcode 如果比作者的新，SDK 头文件里可能冒出新警告而编译失败。可以去掉 `-Werror` 再编，并记下来。
- 两个 Makefile 都写死了 `-target x86_64-apple-macos15.5`。上游作者用这个参数编过，照抄的；如果 Apple 的编译器报不认这个写法，去掉 `-target`（在这台机器上编本来就是对本机）。
- `Makefile.rmd` 链接守护进程时用了 `-no_pie -Wl,-pagezero_size,0x1000`。这是 F6 要求的。编完必须检查：

  ```sh
  otool -l build-rmd/gp108-rmd | grep -A3 'segname __PAGEZERO'    # vmsize 应是 0x0000000000001000
  ```

  如果 Apple 的 `ld` 不接受这个组合，或者页零区不是 4 KB：试 `-no_pie -Wl,-image_base,0x100000000 -Wl,-pagezero_size,0x1000`（程序本体放到 4 GB 以上，把低地址整个让出来）。两种写法都没有在 Mac 上验证过，哪个能过就用哪个，并记下来。

## 8. 代码地图

路径相对 `kit/src/`。

| 要看什么 | 位置 |
|---|---|
| kext 怎么匹配显卡 | `kext/GP108Bridge.cpp:34-57` `probe()` |
| kext 怎么找 ACPI 节点和上级 PCIe 桥 | `kext/GP108Bridge.cpp:60-116` `locateACPIDevices()` |
| kext 启动时做了什么、怎么把显卡藏起来 | `kext/GP108Bridge.cpp:377` `start()`，属性在 `:405-420` |
| 供电控制 | `kext/GP108Bridge.cpp:701` `powerControl()` |
| 用户客户端的权限 | `kext/GP108Bridge.cpp:549-571` `newUserClient()` |
| 显卡信息怎么填的（探针打印的那些） | `kext/GP108Bridge.cpp:586` `fillDeviceInfo()` |
| VBIOS 的几个来源 | `kext/GP108Bridge.cpp:201-331` |
| 用户客户端的方法表 | `kext/GP108Bridge.cpp:840` 起的 `sMethods[]`；编号定义在 `include/GP108BridgeShared.h` |
| RM 镜像怎么加载、放在哪 | `rm_macos/elf64_rm_loader.c:198` `gp108_elf64_load_rm()` |
| RM 启动流程 | `rm_macos/macos_nv_os.c:1843` `gp108_rm_bootstrap()` |
| 守护进程主流程 | `rm_macos/gp108_rmd.c:1157` `main()` |
| 移植补丁：向硬件查芯片参数 | `rm_macos/gp108_rmd.c:1008-1146`，主要是 `fill_hw_info()` |
| 守护进程和 NVK 之间的通信协议 | `rm_macos/gp108_rmd_ipc.h`；客户端一侧 `rm_macos/gp108_nvk_bridge_rm.c` |
| NVK 的 macOS 后端怎么使用芯片参数 | `mesa_macos/src/nouveau/vulkan/nvkmd/macos/nvkmd_macos.c:1120-1154` |
| 探针每项测试做了什么 | `tools/gp108_probe.cpp` |
| 移植补丁本身 | `kit/patches/0001-query-the-chip-facts-instead-of-the-MX250-constants.patch` |

## 9. 后面的阶段：只给入口

T0 和 T1 通过、结果带回看过之后再做。这里只是让资料好找。

**T2，Mesa NVK 出第一帧。**

- 上游的 Mesa 补丁：`kit/src/patches/mesa-26.3.1-macos-nvk.patch`。它新增的 macOS 后端在 `kit/src/mesa_macos/`，编译时要拷进 Mesa 源码树。
- Mesa 26.3.1 官方发行包没有放进这个包（92 MB）。做这个包的那台 Windows 能从官方归档下载到，这台 Mac 不一定能：

  ```
  https://archive.mesa3d.org/mesa-26.3.1.tar.xz
  91,661,844 字节
  sha256 4e4e438eac7b840a9383988cbb7c08dad8041da544b9319fc26d319fa7348961
  ```

- 上游没有给 Mesa 的构建方法。Mesa 的 NVK 用 meson、ninja、LLVM，NAK 编译器是 Rust 写的，另外要 Python 3。
- NullMoth 是怎么在 macOS 上构建 NVK 的，可以参考 `reference/` 里它源码的 `build/build_nvk.sh`、`nvk/nvk-macos.patch`、`gl/mesa/build_nvk_floor.sh`、`docs/NVK-BASE-AND-HEADERS.md`、`docs/HOW-IT-WORKS.md`。它针对的是它自己的 Mesa 版本，不能直接照搬。
- 作者的安装包 `reference/NVIDIA-MX250-Driver-1.1.0.pkg` 里有一份他用 Apple 工具链编好的 `libvulkan_nouveau.dylib`（19.9 MB，Vulkan 1.3.363）、Vulkan 加载器、ICD 清单、他那张卡的 VBIOS 和 `gp108/` 固件。`pkgutil --expand-full` 可以解开。这是 v1.1.0 的，和包里 v2.0.0 的源码不是同一版，但它是在真机上跑通过的那一版用户态，可以拿来对照和试。
- 上游 NVK 后端里 `mp_per_tpc = 1`（`nvkmd_macos.c:1133`）。配合上游报的 3 个 TPC，等于告诉 NVK 那张 MX250 只有 3 个 SM，而它实际是 6 个。这可能是上游自己的问题，还没有动。
- 上游自带的测试程序：`kit/src/tools/gp108_vulkan_selftest.c`、`gp108_vkcube_macos.m`、`mx250_bench.c`。Vulkan 加载器的做法在 `kit/src/tools/gen_vulkan_loader.py`。

**T3，Metal 拦截层。** 上游的拦截代码在 `kit/src/tools/mx250_metal_interpose.m` 和启动器 `mx250-metal-run`。它在运行时要加载 `libnvmtl_translate.dylib`（把 Metal 着色器翻译成 Vulkan 的组件）：上游 README 说它是外部的 LGPL-3.0 组件，不在上游仓库里，也不在这个包里。NullMoth 源码的 `translator/` 是一个 LGPL-3.0 的同类翻译器（基于 metal2vulkan），是不是同一个东西没有核实。

**T4，让 1050 点亮 HDMI。** 没人在 Pascal 上做过。需要的四样东西：

| 部分 | 在哪 |
|---|---|
| NVIDIA 的显示模块 | `kit/nvidia-470/src/nvidia-modeset/nv-modeset-kernel.o`，原样加载 |
| 显示模块在 macOS 上的系统接口层 | NullMoth 源码的 `kexts/NVRM/os-nvkms-xnu.cpp`（GPL） |
| 帧缓冲 kext，把画面交给 WindowServer | NullMoth 源码的 `kexts/NVRM/fb/nvrm-fb.cpp`、`kexts/NVRMFB/`（GPL） |
| RM | T1 的守护进程 |

和这台机器的情况直接相关的资料：NullMoth 的 `docs/HYBRID-LAPTOPS.md`、`docs/HYBRID-TESTER-PLAN.md`、`docs/DISPLAY-AUDIO-MAPPING.md`、`docs/NVRMFB-HOTPLUG-LIFECYCLE.md`；`reference/nullmoth-issues/issue14-comments.md` 里有人向 NullMoth 要过正好是 "GTX 10 系列，特别是 1050 Mobile" 的支持。提醒：NullMoth 在 macOS 26 上让一台 Pascal 笔记本的外接屏出过全黑的情况（issue #720，见 `kit/docs/findings.md` §2.4）。

## 10. 回报格式

打一个包，文件名 `gp1050-results-<日期>.zip`，放在桌面，交给机器主人带回给 Windows 那边。里面要有：

1. **`ANALYSIS.md`**，按这个结构写：

   ```
   # 结论
   T0：通过 / 没通过 / 没做。一句话说明。
   T1：通过 / 没通过 / 没做。一句话说明。
   # 环境
   第 0 步那些命令的输出
   # 实际发生的事
   按时间顺序，每一步做了什么、看到了什么。命令和关键输出原样贴
   # 和预期不一致的地方
   每一条写：预期（引用 HANDOFF 的哪一条）、实际、原因（查清了就写，没查清写“未知”）
   # 改动
   对 kit/run.sh、源码、Makefile、EFI 做的每一处改动，附 diff 和理由
   # 假设核对
   A1 到 A12 里实际验证过的，逐条写“相符 / 不相符 + 证据”
   # 还没解决的
   # 建议的下一步
   ```

2. **每次运行 `run.sh` 产生的报告目录**（`kit/report-<时间>/`），或者桌面上的 `gp1050-report-<时间>.zip`。失败的那次尤其要带。
3. **改过的文件**：改过的 `kit/run.sh` 等，连同 diff。
4. **内核日志**：`log show --last boot --predicate 'process == "kernel"' --style compact` 里和 `GP108`、`maple` 有关的行；重启过的话，重启之前那次启动的也要（`log show --last 1d …`）。

不要放进去的：序列号、UUID 之类的个人信息。`system_profiler` 的输出记得过滤。

## 11. 红线

- 不修改 `nv-kernel.o` 和 `nv-modeset-kernel.o`。它们是 NVIDIA 的闭源二进制，取自 NVIDIA 的 FreeBSD 驱动包 470.256.02。包里没有带 NVIDIA 的许可文本；这套东西只给机器的主人自己用。整套办法的前提就是“原样加载”。
- 不关闭 SIP。上游明确说不需要。
- 不跳过备份。EFI 分区上必须有 `config.gp1050-backup.plist` 之后才算部署完成；脚本会自己核对。
- T0 没全过，不做 T1。
- 不设 `GP108_TDP_EXCEED`。那是上游给自己那张卡调的，没人知道在这台机器上会怎样。
- 不让守护进程长时间运行，也不要去掉它身上脚本设的 40 秒空闲退出。
- 改 EFI、重启、做 T1，先问机器的主人。
- 进不了系统时的还原办法写在 `kit/README.txt` 里：从 Windows 挂载 EFI 分区，把 `config.gp1050-backup.plist` 改名覆盖 `config.plist`，删掉 `Kexts/GP108Bridge.kext`。

## 12. 这个包是怎么做出来的

Windows 那边没有 macOS，也没有 Apple 的工具链。做法是：

- 用 Zig 自带的 clang 和 lld，加 macOS 15.5 SDK，交叉编译（`dev/tools/bench/setup.sh`、`xb.sh`）。
- kext 用上游作者发布的预编译版，和 v2.0.0 源码核对过（F3）。
- `run.sh` 在替身工具上测试：模拟的 PlistBuddy、plutil、diskutil、探针和守护进程（`dev/tools/bench/runsh-test/`）。18 个场景，每次组包前自动跑。替身实现的是对 macOS 工具的理解，所以它只能证明脚本自己的流程是对的，证明不了那些理解。
- 组包时校验：文件逐个核对校验值、没有 Windows 的回车符、没有 macOS 的伴生文件，zip 用两种方式验证能解开。

测试过程中查出并修了 7 个脚本问题，都记在 `kit/docs/findings.md` §6。其中三个在真机上必然出现：`diskutil` 的输出格式、给 JSON 补逗号的 `sed`、还原时取错了备份。

所以，对这个包的正确预期是：**流程是对的，细节可能和真机对不上，对不上的地方脚本会停下而不是乱写。** 你的工作很大一部分就是把这些对不上的地方找出来、查清、修好。
