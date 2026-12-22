# nullmoth-1050

目标：让 Dell G3 3579 上的 GTX 1050 Mobile（GP107）在 macOS 里真正被用上。

## 这台机器

- i5-8300H（UHD 630）+ GTX 1050 Mobile，PCI `10de:1c8d`。
- macOS 15 Sequoia。
- 只有 USB-A，没有 USB-C。内屏接在核显上，HDMI 口接在 1050 上。

## 现在到哪了（2026-12-22）

**给那台机器的包做好了：`kit/gp1050-kit-<日期>.zip`，26 MB。** 拷过去运行 `bash run.sh`，不需要在那台机器上装编译工具。包里的 `README.txt` 是完整说明。

**给黑苹果上那个 AI 的交接包：`handoff/gp1050-handoff-<日期>.zip`。** 里面是 kit、参考资料（NullMoth 源码、NVIDIA 开源内核驱动、mx250 原版、作者安装包）和 `HANDOFF.md`：哪些核实过、哪些还是假设、每一步怎么做、出问题怎么查、怎么回报。包里的 `README.txt` 有一段可以直接发给那边 AI 的话。

已经做实的：

- kext 源码、探针、守护进程（带 GTX 1050 移植补丁）用 macOS 15.5 SDK 在这台 Windows 上全部零诊断编译通过，两个用户态程序链成了 macOS 可执行文件。
- 上游作者发布的预编译 kext 与 v2.0.0 源码一致，直接拿来用。
- `run.sh`（备份 EFI、改配置、部署、还原、测试、打包报告）在模拟的 macOS 工具上跑通，18 个场景固化成了回归测试，每次组包前自动跑。

过程中查出来并修掉了 10 个问题（见 `docs/findings.md` §5、§6）。其中三个只在真机上才会暴露：守护进程缺一个链接参数、必然启动失败；补丁把 1050 的芯片号写错；脚本会把没挂载的 EFI 分区当成已挂载。

**还没有任何代码在这台机器上运行过。** 交叉编译出的程序和 `run.sh` 本身都要等上机。

## 需要你做的

1. 把 zip 拷到 Dell，解压。
2. 在解压出来的文件夹里运行 `bash run.sh`，它会问“现在改 EFI 吗？”，输入 `y`。
3. 重启，先运行 `bash run.sh --no-t1` 只看 T0；T0 通过、存好手头的东西之后，再运行 `bash run.sh --test` 做 T1。
4. 把桌面上的 `gp1050-report-<日期>.zip` 带回来。

交给那边的 AI 做的话，看 `handoff/gp1050-handoff-<日期>.zip` 里的 `README.txt`。

如果中途卡住，脚本会打印“停下了：……”，把那段话带回来。如果重启后进不了系统，包里的 `README.txt` 写了从 Windows 还原的办法。

## 路线

| | 路线 A：NullMoth legacyrm | 路线 B：mx250-macos-driver |
|---|---|---|
| 原理 | NVIDIA 387（10.13）的资源管理器留在内核里，加一个桥接 kext | NVIDIA 470（FreeBSD 版）的资源管理器二进制原样加载到用户态，配一个一千四百行的桥接 kext |
| 现状 | 没有任何一张 Pascal 卡跑出加速 | 在 MX250（GP108）上跑出了 Vulkan 计算、3D、逐应用的 Metal |
| 做成后能得到 | 系统级的第二块 Metal 设备，所有程序可见 | Vulkan 程序；用包装器启动的 Metal 程序；计算 |
| 系统要求 | 只支持 macOS 26，要关 SIP | 作者实测 macOS 15，SIP 可以不关 |
| 对这台机器 | **macOS 15 上装不上**，路线关闭 | 主路线 |

## 外接屏

没有 USB-C，所以唯一的视频口是接在 1050 上的 HDMI。

- **macOS 15 下现在点不亮 HDMI。** 路线 B 不驱动任何视频输出；路线 A 装不上，而且在 26 上笔记本外接屏实测是黑的。
- 要让路线 B 点亮 HDMI，需要另写一整条显示通路（计划里的 T4），这是计算跑通之后的事。
- 现在可行的两个办法：
  1. **Windows 下走 HDMI。** 1050 的原生驱动，2K 120Hz 没问题。
  2. **macOS 下用 DisplayLink 的 USB 3.0 外接显卡**，接 USB-A 口。能出 2K，一般只到 60Hz（具体型号没核实）。黑苹果上装它的内核扩展需要放宽 SIP。

## 目录

- `kit/gp1050-kit-<日期>.zip`：给那台机器的包；`kit/gp1050-kit/` 是它解压后的样子。
- `kit-src/`：包的源文件（`run.sh`、`README.txt`）。
- `handoff/gp1050-handoff-<日期>.zip`：交接包；`handoff/gp1050-handoff/` 是它解压后的样子。`handoff-src/` 是其中 `HANDOFF.md` 和 `README.txt` 的源文件，`tools/make-handoff.sh` 组这个包。
- `THIRD-PARTY-NOTICES.md`、`licenses/`：仓库里第三方组件的许可声明。
- `DOWNLOADS.md`：仓库里没有的每一样东西，从哪个公开地址下载，校验值是多少。

## 仓库里没有的

每一样从哪个公开地址下载、校验值是多少，见 `DOWNLOADS.md`。2026-12-22 按那些地址逐条重新下载核对过，拿到的文件和当初用的逐文件相同。

- `kit/`、`handoff/`：组包产物，由 `tools/make-kit.sh`、`tools/make-handoff.sh` 生成。
- `route-b/third_party/`：NVIDIA FreeBSD 驱动包 470.256.02 里需要的 40 个文件，42 MB。其中两个内核二进制是 NVIDIA 的闭源软件，不从这里再分发。克隆后取回来：

      bash tools/fetch-nvidia-470.sh

  它从 NVIDIA 下载整包，核对 `route-b/README.md` 记的校验值，再按 `route-b/third_party.manifest` 逐个核对后放到原处。交叉编译和组包之前都要先做这一步。
- `tools/make-handoff.sh` 还要用 2026-12-22 下载的参考资料（NullMoth 源码、NVIDIA 开源内核驱动、mx250 原版归档、作者安装包、issue 记录）。脚本开头记着它们的校验值，默认从 `/tmp/nullmoth-src-fA1xVS` 和 `/tmp/mxpkg-dl` 取，可以用环境变量 `GP1050_DOWNLOADS`、`GP1050_MXPKG` 指到别处。

## 从 GitHub 克隆之后（在 Mac 上）

    git clone https://github.com/tangqiaojian/nullmoth-1050.git
    cd nullmoth-1050
    bash tools/fetch-nvidia-470.sh            # 取回 NVIDIA 的 40 个文件（见上一节）
    bash tools/assemble-kit.sh                # 组出 kit/gp1050-kit
    bash kit/gp1050-kit/run.sh --build        # 用这台 Mac 的 Xcode 命令行工具编出探针、守护进程和 kext

组出来的 `kit/gp1050-kit` 和交接包里的 `kit/` 是同一套文件，只少在 Windows 上交叉编译的两个程序，所以要先 `--build`（没有 Xcode 命令行工具的话先 `xcode-select --install`）。之后和 `kit/README.txt` 写的一样：`bash kit/gp1050-kit/run.sh` 部署，重启，`bash kit/gp1050-kit/run.sh --test --no-t1` 看 T0。

给 AI 助手的说明在 `handoff-src/HANDOFF.md`。它讲的是交接包的目录（`kit/`、`reference/`、`dev/`）；从克隆组出来的只有 `kit/` 这一部分，没有 `reference/` 和 `dev/`。这条路没有在 Mac 上验证过。
- `docs/findings.md`：调研发现，带源码位置，区分已核实和未核实。
- `docs/plan.md`：分阶段计划和验收标准。
- `docs/results.md`：怎么读带回来的报告。
- `route-b/`：上游源码快照、移植补丁、NVIDIA 头文件和 RM 二进制、`Makefile.rmd`。说明见 `route-b/README.md`。
- `prebuilt-upstream/GP108Bridge.kext`：上游作者发布的预编译 kext，包里用的就是它。
- `tools/`：组包脚本、zip 生成和校验、结构体字段偏移比较、括号检查；`tools/bench/` 是在这台 Windows 上交叉编译和测试 `run.sh` 用的东西。
- `upstream/nullmoth-legacyrm-findings.md`：给 NullMoth 的 issue 草稿，未发。
