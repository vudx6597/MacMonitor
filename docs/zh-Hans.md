# BoltScope

[English](../README.md) · [Tiếng Việt](../docs/vi.md) · [简体中文](../docs/zh-Hans.md) · [日本語](../docs/ja.md)

在菜单栏查看 CPU、内存和磁盘活动。打开主窗口，了解应用及其辅助进程一共占用了多少资源。

**[GitHub 发布页](https://github.com/vudx6597/MacMonitor/releases/latest)** · macOS 14+ · Apple silicon & Intel · Liquid Glass (macOS 26+)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="zh-Hans-dark.png">
  <img src="zh-Hans.png" width="100%" alt="BoltScope 主窗口与示例进程">
</picture>

*BoltScope 主窗口与示例进程*

## 功能

- **进程：**列表或树状视图，显示每个进程及每组的 CPU、内存、磁盘和网络。会提醒未签名或下载的可执行文件、启动项以及对外开放的端口。可选按应用提醒，把应用和其辅助进程合计。
- **菜单栏：**实时 CPU、内存和磁盘，一键清理内存，以及所有工具的快捷入口。
- **清理：**缓存、日志、浏览器和应用缓存、开发工具缓存、已删除应用的残留、大文件和废纸篓，按卡片分组，可打开逐项选择。
- **项目：**在你选择的文件夹中查找 `node_modules`、`.build`、`DerivedData` 等构建目录。
- **卸载：**删除应用及其残留。Application Support 和 Containers 中的数据只有在你勾选时才会删除。
- **优化：**刷新 Quick Look、DNS、Launch Services 等 macOS 缓存，每项任务单独显示结果。
- **分析：**查看哪些文件夹最占空间，并把选中的项目移到废纸篓。
- **内存：**退出你选择的应用，并清除内存中的磁盘缓存。

## 清理之前

- 每个文件在删除前都会再次检查：是否仍是扫描到的同一文件、所在位置是否正确、是否有应用正在使用。扫描后发生变化的文件会被跳过并说明原因。
- 大文件（备份、Xcode 归档、模拟器、模型和工具数据）从不默认勾选。
- 已删除应用的残留和损坏的偏好设置文件会移到废纸篓，可以恢复。
- 结果页分别显示已删除的大小、移到废纸篓的大小和可用空间的变化。
- 需要管理员权限的任务会通过 macOS 询问密码。在“内存”工具中，你可以添加一条规则，只允许你的账户无需密码运行 `/usr/sbin/purge`（`/etc/sudoers.d/macmonitor-purge`），并可随时移除。

## 资源占用

在 8 GB 内存的 MacBook Pro M1 上测得：打开主窗口时约占单核 0.7 %，隐藏时约 0.6 %，内存约 40 MiB，磁盘占用 3 MB。窗口可见时每 5 秒采样一次，否则每 15 秒一次。进程和监听端口直接从 macOS 读取，不再每次运行 `ps` 和 `lsof`。

```sh
swift Tools/bench.swift cpu "$PWD/BoltScope.app" --runs 3 --minutes 5   # CPU、内存、唤醒次数
swift Tools/bench.swift soak "$PWD/BoltScope.app" --hours 8 --out soak.csv
swift run -c release Bench cancel --files 300000                        # 取消延迟
```

## 安装和使用

1. 打开 DMG 或解压 ZIP，将 BoltScope.app 拖入“应用程序”。应用采用临时签名，未经 Apple 公证。如果 macOS 阻止启动，可按下方步骤自行编译。 旧版本的应用名为 `MacMonitor.app`。
2. 切换到树状视图。父进程的资源统计已包含子进程，无需重复相加。
3. 选择进程，查看签名、网络活动和自动启动项。停止进程前请先查看警告原因。单凭警告无法判断是否为恶意软件。
4. 可将快照导出为 CSV 或 JSON。分享前请检查文件路径和进程名称。

## 从源码构建

```sh
git clone https://github.com/vudx6597/MacMonitor.git
cd MacMonitor
./test.sh
./build.sh
open BoltScope.app
```

使用 Xcode 26 或更高版本及 macOS 26 SDK。提交所有更改后，运行以下脚本生成通用版 DMG、ZIP 和 SHA-256 校验和 `./Tools/package.sh`

`.build/releases/2.1.1/` · `BoltScope-2.1.1-universal.dmg` · `BoltScope-2.1.1-universal.zip` · `SHA256SUMS.txt`

## 许可证

BoltScope 是自由软件，采用 [GNU 通用公共许可证第 3 版](../LICENSE)。你可以使用、研究、修改和分享它。如果分发修改后的版本，必须以相同许可证公开其源代码。

磁盘清理的类别改编自 tw93 的 [Mole](https://github.com/tw93/mole)，它同样采用 GPL-3.0 许可证。
