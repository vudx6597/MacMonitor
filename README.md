# BoltScope

[English](README.md) · [Tiếng Việt](docs/vi.md) · [简体中文](docs/zh-Hans.md) · [日本語](docs/ja.md)

Track CPU, memory and disk activity from the menu bar. Open the dashboard to find which app and helper processes are using resources together.

**[GitHub releases](https://github.com/vudx6597/MacMonitor/releases/latest)** · macOS 14+ · Apple silicon & Intel · Liquid Glass (macOS 26+)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/en-dark.png">
  <img src="docs/en.png" width="100%" alt="BoltScope dashboard with sample processes">
</picture>

*BoltScope dashboard with sample processes*

## What's inside

- **Processes:** a flat or tree view with CPU, memory, disk and network per process and per group. Warnings cover unsigned or downloaded executables, startup entries and ports open to the network. Optional per-app alerts add up an app and its helpers.
- **Menu bar:** live CPU, memory and disk, a one-click memory clean and shortcuts to every tool.
- **Clean:** caches, logs, browser and app caches, developer caches, leftovers of removed apps, large items and the Trash, grouped in cards you can open and pick from.
- **Projects:** build folders such as `node_modules`, `.build` and `DerivedData` inside the folders you choose.
- **Uninstall:** removes an app with its leftovers. Data in Application Support and Containers is only removed if you select it.
- **Optimize:** refreshes Quick Look, DNS, Launch Services and other macOS caches, with a result for each task.
- **Analyze:** shows which folders take the most space and moves what you choose to the Trash.
- **Memory:** quits the apps you choose and clears the disk cache in RAM.

## Before you clean

- Each file is checked again right before it is removed: its identity, the folder it is in, and whether an app still uses it. A file that changed since the scan is skipped and listed with the reason.
- Large items (backups, Xcode archives, simulators, model and tool data) are never selected for you.
- Leftovers of removed apps and broken preference files go to the Trash, so you can restore them.
- The result screen shows deleted bytes, bytes moved to the Trash and the change in free space separately.
- Tasks that need administrator rights ask for your password through macOS. The Memory tool can optionally add a rule that lets your account run only `/usr/sbin/purge` without a password (`/etc/sudoers.d/macmonitor-purge`). You can remove the rule there at any time.

## Resource use

Measured on a MacBook Pro M1 with 8 GB of memory: about 0.7 % of one core with the dashboard open, about 0.6 % when hidden, about 40 MiB of memory, and 3 MB on disk. BoltScope samples every 5 seconds while its window is on screen and every 15 seconds otherwise. It reads processes and listening ports directly from macOS instead of running `ps` and `lsof` each time.

```sh
swift Tools/bench.swift cpu "$PWD/BoltScope.app" --runs 3 --minutes 5   # CPU, memory, wakeups
swift Tools/bench.swift soak "$PWD/BoltScope.app" --hours 8 --out soak.csv
swift run -c release Bench cancel --files 300000                        # cancel latency
```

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

`.build/releases/2.1.1/` · `BoltScope-2.1.1-universal.dmg` · `BoltScope-2.1.1-universal.zip` · `SHA256SUMS.txt`

## License

BoltScope is free software under the [GNU General Public License v3.0](LICENSE). You can use, study, change and share it. If you distribute a modified version, you must release its source code under the same license.

The disk cleaning categories are adapted from [Mole](https://github.com/tw93/mole) by tw93, which is also licensed under GPL-3.0.
