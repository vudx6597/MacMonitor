# BoltScope

[English](../README.md) · [Tiếng Việt](../docs/vi.md) · [简体中文](../docs/zh-Hans.md) · [日本語](../docs/ja.md)

メニューバーで CPU、メモリ、ディスクの使用状況を確認できます。メイン画面ではアプリと補助プロセスの合計使用量を調べられます。

**[GitHub リリース](https://github.com/vudx6597/MacMonitor/releases/latest)** · macOS 14+ · Apple silicon & Intel · Liquid Glass (macOS 26+)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="ja-dark.png">
  <img src="ja.png" width="100%" alt="サンプルプロセスを表示した BoltScope">
</picture>

*サンプルプロセスを表示した BoltScope*

## 主な機能

- **プロセス：**一覧またはツリー表示で、プロセスごと・グループごとの CPU、メモリ、ディスク、ネットワークを表示します。未署名またはダウンロードした実行ファイル、自動起動項目、外部に公開中のポートを警告します。アプリごとの警告を有効にすると、アプリと補助プロセスを合算します。
- **メニューバー：**CPU、メモリ、ディスクのリアルタイム表示、ワンクリックのメモリ解放、各ツールへのショートカット。
- **クリーンアップ：**キャッシュ、ログ、ブラウザとアプリのキャッシュ、開発ツールのキャッシュ、削除済みアプリの残りファイル、大きな項目、ゴミ箱をカードにまとめ、開いて個別に選べます。
- **プロジェクト：**選んだフォルダ内の `node_modules`、`.build`、`DerivedData` などのビルドフォルダ。
- **アンインストール：**アプリと残りファイルを削除します。Application Support と Containers のデータは選択した場合のみ削除します。
- **最適化：**Quick Look、DNS、Launch Services などの macOS キャッシュを更新し、タスクごとに結果を表示します。
- **分析：**容量を多く使っているフォルダを表示し、選んだ項目をゴミ箱に移動します。
- **メモリ：**選んだアプリを終了し、メモリ上のディスクキャッシュを解放します。

## クリーンアップの前に

- 各ファイルは削除の直前に再確認します。スキャンしたものと同じファイルか、場所が正しいか、アプリが使用中でないかを確かめます。スキャン後に変わったファイルはスキップし、理由を表示します。
- 大きな項目（バックアップ、Xcode アーカイブ、シミュレータ、モデルやツールのデータ）が自動で選択されることはありません。
- 削除済みアプリの残りファイルと壊れた設定ファイルはゴミ箱に移動するので、元に戻せます。
- 結果画面では、削除した容量、ゴミ箱に移動した容量、空き容量の変化を分けて表示します。
- 管理者権限が必要なタスクは macOS がパスワードを求めます。メモリツールでは、自分のアカウントが `/usr/sbin/purge` だけをパスワードなしで実行できるルール（`/etc/sudoers.d/macmonitor-purge`）を追加でき、いつでも削除できます。

## リソース使用量

メモリ 8 GB の MacBook Pro M1 での測定値：メイン画面を開いているとき 1 コアの約 0.7 %、非表示時は約 0.6 %、メモリ約 40 MiB、ディスク 3 MB。ウィンドウ表示中は 5 秒ごと、それ以外は 15 秒ごとに計測します。プロセスと待ち受けポートは、毎回 `ps` や `lsof` を実行せず macOS から直接読み取ります。

```sh
swift Tools/bench.swift cpu "$PWD/BoltScope.app" --runs 3 --minutes 5   # CPU、メモリ、ウェイクアップ
swift Tools/bench.swift soak "$PWD/BoltScope.app" --hours 8 --out soak.csv
swift run -c release Bench cancel --files 300000                        # キャンセルの遅延
```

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

`.build/releases/2.1.1/` · `BoltScope-2.1.1-universal.dmg` · `BoltScope-2.1.1-universal.zip` · `SHA256SUMS.txt`

## ライセンス

BoltScope は [GNU 一般公衆利用許諾書 バージョン 3.0](../LICENSE) のもとで提供されるフリーソフトウェアです。使用、調査、改変、共有ができます。改変版を配布する場合は、同じライセンスでソースコードを公開する必要があります。

ディスククリーンアップの項目は、tw93 による [Mole](https://github.com/tw93/mole)（同じく GPL-3.0）を参考にしています。
