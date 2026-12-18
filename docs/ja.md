# BoltScope

[English](../README.md) · [Tiếng Việt](../docs/vi.md) · [简体中文](../docs/zh-Hans.md) · [日本語](../docs/ja.md)

メニューバーで CPU、メモリ、ディスクの使用状況を確認できます。メイン画面ではアプリと補助プロセスの合計使用量を調べられます。

**[GitHub リリース](https://github.com/vudx6597/MacMonitor/releases/latest)** · macOS 14+ · Apple silicon & Intel · Liquid Glass (macOS 26+)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="ja-dark.png">
  <img src="ja.png" width="100%" alt="サンプルプロセスを表示した BoltScope">
</picture>

*サンプルプロセスを表示した BoltScope*

## インストールと使い方

1. DMG を開くか ZIP を展開し、BoltScope.app をアプリケーションフォルダに移動します。アプリはアドホック署名済みで、Apple の公証は受けていません。起動がブロックされた場合は以下の手順でビルドできます。 旧版のアプリ名は `MacMonitor.app` です。
2. ツリー表示では親プロセスの合計に子プロセスの使用量が含まれます。重複して加算しないようにしてください。
3. プロセスを選択して署名、通信状況、自動起動項目を確認します。停止する前に警告の理由を確認してください。警告だけではマルウェアと断定できません。
4. CSV または JSON に書き出せます。共有する前にファイルパスとプロセス名を確認してください。

## ソースからビルド

```sh
git clone https://github.com/vudx6597/MacMonitor.git
cd MacMonitor
./test.sh
./build.sh
open BoltScope.app
```

Xcode 26 以降と macOS 26 SDK を使用します。変更をコミットしてから次のスクリプトでユニバーサル版の DMG、ZIP と SHA-256 チェックサムを生成できます。 `./Tools/package.sh`

`.build/releases/2.0/` · `BoltScope-2.0-universal.dmg` · `BoltScope-2.0-universal.zip` · `SHA256SUMS.txt`

## ライセンス

BoltScope は [GNU 一般公衆利用許諾書 バージョン 3.0](../LICENSE) のもとで提供されるフリーソフトウェアです。使用、調査、改変、共有ができます。改変版を配布する場合は、同じライセンスでソースコードを公開する必要があります。

ディスククリーンアップの項目は、tw93 による [Mole](https://github.com/tw93/mole)（同じく GPL-3.0）を参考にしています。
