# bench：在这台 Windows 上交叉编译和测试用

给那台 Dell 用的包里有三个预编译的东西：kext、探针、守护进程。kext 是上游作者发布的；另外两个是在这里用
Zig 自带的 clang 和 lld、对着 macOS 15.5 SDK 编出来、链出来的。这里也是 `run.sh` 的回归测试所在。

## 一条命令

    bash tools/bench/setup.sh

`xb.sh` 和组包要用 `route-b/third_party/`。克隆下来的仓库里没有它，先运行 `bash tools/fetch-nvidia-470.sh`。

它会按需下载 Zig 0.17.1 和 macOS 15.5 SDK 到 `/tmp` 下各自的目录（校验 SHA-256），还原 SDK 的链接布局，
从 `route-b/upstream` 加补丁建出源码树，运行 `xb.sh all`，最后跑 `run.sh` 的回归。已有且校验值对得上的东西不重复下载。

之后单独用：

| 命令 | 做什么 |
|---|---|
| `bash tools/bench/xb.sh <kextobj\|probe\|rmd\|all> <源码目录>` | 交叉编译。`rmd` 包括按 `Makefile.rmd` 的库参数链接守护进程 |
| `bash tools/bench/runsh-test/run.sh` | `run.sh` 的 18 个回归场景 |
| `bash tools/make-kit.sh` | 组包。它会先跑回归，不过就不出包 |

## 文件

| 文件 | 用途 |
|---|---|
| `setup.sh` | 重建整个环境 |
| `xb.sh` | 交叉编译。编译参数和上游 `Makefile`、`route-b/build/Makefile.rmd` 一一对应 |
| `mkjunction.js`、`mksymlinks.js` | 在 Windows 上还原 SDK 的符号链接（目录用联接，文件用副本） |
| `xar.js` | 解开 macOS 的 `.pkg`，包括 zlib、gzip、pbzx 和 cpio。取作者的 kext 时用的 |
| `kextcmp.js` | 核对一个编好的 kext 二进制里是否有某份源码的全部字符串和方法名 |
| `macho.js` | 打印 Mach-O 的头部和加载命令 |
| `crcheck.js` | 数字节里的回车符（Git Bash 的 `grep $'\r'` 会误报） |
| `runsh-test/` | `run.sh` 的测试台 |

## 限制

- 没有 Apple 的链接器，kext 只能编到目标文件。kext 的链接只能在 Mac 上做（`bash run.sh --build`）。
- 上游 clang 和苹果 clang 对 SDK 头文件的接受程度不一样，这个环境在自己的 SDK 副本上绕开了两处，见 `xb.sh` 的注释。
- 测试台的替身实现的是我对 macOS 工具的理解。它能证明脚本自己的流程，证明不了那些理解。
