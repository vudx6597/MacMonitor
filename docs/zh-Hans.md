# BoltScope

[English](../README.md) · [Tiếng Việt](../docs/vi.md) · [简体中文](../docs/zh-Hans.md) · [日本語](../docs/ja.md)

在菜单栏查看 CPU、内存和磁盘活动。打开主窗口，了解应用及其辅助进程一共占用了多少资源。

**[GitHub 发布页](https://github.com/vudx6597/MacMonitor/releases/latest)** · macOS 14+ · Apple silicon & Intel · Liquid Glass (macOS 26+)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="zh-Hans-dark.png">
  <img src="zh-Hans.png" width="100%" alt="BoltScope 主窗口与示例进程">
</picture>

*BoltScope 主窗口与示例进程*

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

`.build/releases/2.0/` · `BoltScope-2.0-universal.dmg` · `BoltScope-2.0-universal.zip` · `SHA256SUMS.txt`

## 许可证

BoltScope 是自由软件，采用 [GNU 通用公共许可证第 3 版](../LICENSE)。你可以使用、研究、修改和分享它。如果分发修改后的版本，必须以相同许可证公开其源代码。

磁盘清理的类别改编自 tw93 的 [Mole](https://github.com/tw93/mole)，它同样采用 GPL-3.0 许可证。
