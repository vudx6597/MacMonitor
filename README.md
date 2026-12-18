# BoltScope

[English](README.md) · [Tiếng Việt](docs/vi.md) · [简体中文](docs/zh-Hans.md) · [日本語](docs/ja.md)

Track CPU, memory and disk activity from the menu bar. Open the dashboard to find which app and helper processes are using resources together.

**[GitHub releases](https://github.com/vudx6597/MacMonitor/releases/latest)** · macOS 14+ · Apple silicon & Intel · Liquid Glass (macOS 26+)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/en-dark.png">
  <img src="docs/en.png" width="100%" alt="BoltScope dashboard with sample processes">
</picture>

*BoltScope dashboard with sample processes*

## Install and use

1. Open the DMG or extract the ZIP, then drag BoltScope.app into Applications. The app is ad-hoc signed and has not been notarized. If macOS blocks it, build from source below. Earlier builds are named `MacMonitor.app`.
2. Select **Tree** to see totals for each process and its children. A parent row already includes its children, so adding those rows again would double-count usage.
3. Select a process to review its signature, network activity and startup entries. Check why a warning appeared before stopping anything. A warning alone does not establish that a process is malicious.
4. Export a snapshot as CSV or JSON. Check file paths and process names before sharing it.

## Build from source

```sh
git clone https://github.com/vudx6597/MacMonitor.git
cd MacMonitor
./test.sh
./build.sh
open BoltScope.app
```

Use Xcode 26 or later with the macOS 26 SDK. To create a universal DMG, ZIP and SHA-256 checksums from a clean Git commit, run `./Tools/package.sh`

`.build/releases/2.0/` · `BoltScope-2.0-universal.dmg` · `BoltScope-2.0-universal.zip` · `SHA256SUMS.txt`

## License

BoltScope is free software under the [GNU General Public License v3.0](LICENSE). You can use, study, change and share it. If you distribute a modified version, you must release its source code under the same license.

The disk cleaning categories are adapted from [Mole](https://github.com/tw93/mole) by tw93, which is also licensed under GPL-3.0.
