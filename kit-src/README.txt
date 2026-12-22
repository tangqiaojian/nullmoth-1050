GTX 1050 黑苹果驱动：第一步测试包（gp1050-kit）
================================================

这个包做什么
------------
让 macOS 15 通过一个很小的内核扩展“看见”你的 GTX 1050，并测试 NVIDIA 的资源管理器（RM）能不能在这张
显卡上启动。这一步还不会产生画面，也不会让任何程序变快。它是后面所有工作的地基，没人在这张显卡上做过。

需要准备
--------
1. 把整个 gp1050-kit 文件夹拷到那台 Mac 上（U 盘、局域网都行），放到“下载”或“桌面”。
2. 打开“终端”（应用程序 → 实用工具 → 终端）。

运行
----
在终端里输入 cd、一个空格，把 gp1050-kit 文件夹拖进终端窗口，回车；然后：

    bash run.sh

第一次运行会：
  - 检查这台机器，确认包里的程序能在这里运行；
  - 找到 OpenCore 的 EFI 分区，把整个 EFI 备份到你的用户目录（gp1050-backup-日期）；
  - 在副本上改 config.plist：登记 kext、关掉给独显断电的 SSDT、去掉 -wegnoegpu。每一步都读回来核对，
    对不上就停下，不写入任何东西；
  - 问你“现在改 EFI 吗？”。输入 y 才会写入，并要求管理员密码。

然后重启，再运行一次：

    bash run.sh

这一次会自动做测试，并在“桌面”生成  gp1050-report-日期.zip 。把这个文件发回来。

其他命令
--------
    bash run.sh --test      只做测试，不碰 EFI
    bash run.sh --no-t1     T0（桥接 kext 的测试）做完就停，不启动 NVIDIA RM。第一次重启后建议先用这个
    bash run.sh --restore   还原：删掉 kext，config.plist 换回原版
    bash run.sh --build     不用包里预编译的程序，在这台 Mac 上自己编译（先运行 xcode-select --install）

默认不带参数时，T0 通过后脚本会接着做 T1（加载 NVIDIA RM，第一次真正初始化显卡，最多 40 秒）。想先只看 T0 的
结果，重启后第一次用  bash run.sh --no-t1  ；确认 T0 通过、存好手头的东西之后，再用  bash run.sh --test  做 T1。

如果中途卡在某一步
------------------
脚本会打印“停下了：……”并说明原因，这时它没有改动 EFI。把屏幕上的内容和 kit 文件夹里最新的
report-日期 目录一起发回来。常见的两种：
  - 找不到带 OpenCore 的 EFI 分区：把“磁盘工具”里 EFI 分区的信息发回来。
  - 预编译的探针跑不起来：先运行  xattr -cr "gp1050-kit 文件夹"  再试  bash run.sh --test ；还不行就用 --build。

万一重启后进不了系统
--------------------
原版配置留了两份：用户目录下的  gp1050-backup-日期/EFI/OC/config.plist，和 EFI 分区上的
EFI/OC/config.gp1050-backup.plist。后者在任何能读写 FAT 分区的系统里都能改回来。Windows 下用管理员身份打开
PowerShell：

    mountvol S: /S
    然后进入 S:\EFI\OC，把 config.gp1050-backup.plist 改名覆盖 config.plist，
    再删除 S:\EFI\OC\Kexts\GP108Bridge.kext。

风险
----
  - 第一次运行只往 EFI 里加一个 kext、改一份配置。内屏接在核显上，这个 kext 不碰显示。最坏的情况是它加载失败。
  - 第二次运行会第一次真正初始化显卡，最多 40 秒。卡死或自动重启是有可能的；重启后机器和原来一样，
    系统里没有装进任何东西。
  - 这个 kext 把显卡的硬件地址映射给普通程序，安全性不如苹果自己的驱动模型，只适合折腾用的机器。
  - 改完后 kext 会把独显在“系统信息”里显示成 "MX250 (2 GB)"，这只是上游写死的显示名称，不影响功能。

包里的东西
----------
  prebuilt/GP108Bridge.kext    上游作者编译的桥接内核扩展（取自其 v1.1.0 发布包，与 v2.0.0 源码一致）
  prebuilt/gp108-probe         测试工具
  prebuilt/gp108-rmd           守护进程，带 GTX 1050 移植补丁
  nvidia-470/                  NVIDIA 官方 FreeBSD 470.256.02 驱动包中的 RM 二进制（nv-kernel.o）和头文件
  src/                         上游 iyllyt/mx250-macos-driver v2.0.0 的源码，已打移植补丁（--build 时用）
  build/、patches/             在 Mac 上自己编译用的 Makefile，以及移植补丁本身
  docs/                        调研笔记、计划、怎么读结果
  SHA256SUMS.txt               所有文件的校验值
