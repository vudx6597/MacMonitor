// Strings of the cleanup tab and the menu bar panel. Same format as `Language.table`:
// vi (the key) | en | zh-Hans | ja, one row per string.
extension Language {
    static let tools = """
        %@ trên %@ · Áp lực %@|%@ of %@ · %@ pressure|%@ / %@ · 压力%@|%@ / %@ · 負荷 %@
        %@ vẫn đang chạy.|%@ is still running.|%@ 仍在运行。|%@ はまだ実行中です。
        %d lõi|%d cores|%d 核|%d コア
        %d mục|%d items|%d 项|%d 項目
        %d mục bị bỏ qua|%d items skipped|跳过 %d 项|%d 項目をスキップ
        %d mục đã chọn|%d selected|已选 %d 项|%d 項目を選択
        %d snapshot|%d snapshots|%d 个快照|%d 個のスナップショット
        %d thư mục · %@|%d folders · %@|%d 个文件夹 · %@|%d フォルダ · %@
        %d tác vụ đã chọn|%d tasks selected|已选 %d 项任务|%d 件のタスクを選択
        %d ứng dụng · %@|%d apps · %@|%d 个应用 · %@|%d 個のアプリ · %@
        Buộc thoát? Dữ liệu chưa lưu sẽ mất.|Force quit? Unsaved data will be lost.|强制退出？未保存的数据将丢失。|強制終了しますか？未保存のデータは失われます。
        Buộc thoát…|Force Quit…|强制退出…|強制終了…
        Bản build đã lưu trữ để nộp App Store|Archived builds for App Store submission|用于提交 App Store 的归档构建|App Store 提出用のアーカイブ
        Bản sao lưu bị xoá không thể khôi phục. Chỉ xoá khi đã có bản sao lưu khác.|Deleted backups cannot be recovered. Only delete them if you have another backup.|删除的备份无法恢复。仅在已有其他备份时删除。|削除したバックアップは復元できません。別のバックアップがある場合のみ削除してください。
        Bản sao lưu iPhone, iPad|iPhone and iPad backups|iPhone 和 iPad 备份|iPhone・iPad のバックアップ
        Bảo trì định kỳ|Periodic maintenance|定期维护|定期メンテナンス
        Cache Simulator|Simulator caches|模拟器缓存|シミュレータのキャッシュ
        Cache và các mục đã chọn bị xoá hẳn, không vào Thùng rác. File sót của ứng dụng đã gỡ được chuyển vào Thùng rác.|Caches and selected items are deleted permanently, not moved to the Trash. Leftovers of removed apps go to the Trash.|缓存和所选项目将被永久删除，不会移到废纸篓。已删除应用的残留文件会移到废纸篓。|キャッシュと選択した項目はゴミ箱を経由せず完全に削除されます。削除済みアプリの残りファイルはゴミ箱に移動します。
        Cache, nhật ký, trình duyệt, công cụ lập trình, file sót của ứng dụng đã gỡ và Thùng rác. Chưa xoá gì cho đến khi bạn xác nhận.|Caches, logs, browsers, developer tools, leftovers of removed apps and the Trash. Nothing is deleted until you confirm.|缓存、日志、浏览器、开发工具、已删除应用的残留文件和废纸篓。确认前不会删除任何内容。|キャッシュ、ログ、ブラウザ、開発ツール、削除済みアプリの残りファイル、ゴミ箱。確認するまで何も削除しません。
        Chuyển %@ vào Thùng rác?|Move %@ to the Trash?|将 %@ 移到废纸篓？|%@ をゴミ箱に移動しますか？
        Chuyển vào Thùng rác|Move to Trash|移到废纸篓|ゴミ箱に移動
        Chuyển vào Thùng rác…|Move to Trash…|移到废纸篓…|ゴミ箱に移動…
        Chưa gỡ xong %@|Could not fully remove %@|未能完全移除 %@|%@ を完全には削除できませんでした
        Chưa rõ lần dùng|Last use unknown|上次使用时间未知|最終使用日不明
        Chưa thoát: %@|Still open: %@|仍未退出：%@|まだ起動中：%@
        Chạy|Run|运行|実行
        Chạy các tác vụ dọn log hằng ngày, tuần, tháng của macOS|Runs macOS's daily, weekly and monthly log cleanup|运行 macOS 每日、每周和每月的日志清理|macOS の日次・週次・月次のログ整理を実行
        Chỉ cache, giữ lịch sử, mật khẩu và cookie|Caches only; history, passwords and cookies stay|仅缓存，保留历史记录、密码和 Cookie|キャッシュのみ。履歴・パスワード・Cookie は残ります
        Chỉ lấy thư mục nằm cạnh tệp dự án (package.json, Cargo.toml, Package.swift…). Thư mục sửa trong 7 ngày gần đây không được chọn sẵn.|Only folders next to a project file (package.json, Cargo.toml, Package.swift…). Folders changed in the last 7 days are not preselected.|仅包含项目文件（package.json、Cargo.toml、Package.swift…）旁边的文件夹。最近 7 天修改过的文件夹不会预选。|プロジェクトファイル（package.json、Cargo.toml、Package.swift…）の隣にあるフォルダのみ。7 日以内に変更されたフォルダは選択されません。
        Chọn một ứng dụng|Select an App|选择应用|アプリを選択
        Chọn thư mục…|Choose Folder…|选择文件夹…|フォルダを選択…
        Chọn tất cả|Select All|全选|すべて選択
        Cài đặt, cache và dữ liệu của ứng dụng không còn trên máy · chuyển vào Thùng rác|Settings, caches and data of apps no longer installed · moved to the Trash|已不在本机的应用的设置、缓存和数据 · 移到废纸篓|インストールされていないアプリの設定・キャッシュ・データ · ゴミ箱に移動
        Các mục được chuyển vào Thùng rác, có thể khôi phục nếu cần.|Items go to the Trash and can be put back if needed.|项目将移到废纸篓，需要时可以恢复。|項目はゴミ箱に移動し、必要なら元に戻せます。
        Các thư mục này được tạo lại khi bạn cài lại thư viện hoặc build lại dự án.|These folders come back when you reinstall dependencies or build again.|重新安装依赖或重新构建时会重新生成这些文件夹。|依存関係の再インストールや再ビルドで再作成されます。
        Cân nhắc|Review|请斟酌|要確認
        Cấp quyền…|Grant Access…|授予权限…|アクセスを許可…
        Cần mật khẩu|Password|需要密码|パスワード
        Docker mất toàn bộ image và container. Các thư viện và model sẽ phải tải lại.|Docker loses all images and containers. Libraries and models must be downloaded again.|Docker 将丢失所有镜像和容器。库和模型需要重新下载。|Docker のイメージとコンテナはすべて失われます。ライブラリとモデルは再ダウンロードが必要です。
        Dung lượng|Size|大小|サイズ
        Dùng|Used|使用于|使用
        Dọn %@?|Clean %@?|清理 %@？|%@ を削除しますか？
        Dọn thư mục build của dự án|Clean project build folders|清理项目构建文件夹|プロジェクトのビルドフォルダを削除
        Dọn trạng thái cửa sổ cũ|Clear old window state|清除旧的窗口状态|古いウインドウ状態を消去
        Dữ liệu lớn của công cụ|Large tool data|大型工具数据|ツールの大きなデータ
        Dữ liệu đi kèm|App data|附带数据|関連データ
        Dự án|Projects|项目|プロジェクト
        File sót lại của ứng dụng đã gỡ|Leftovers of removed apps|已删除应用的残留文件|削除済みアプリの残りファイル
        Giám sát|Monitor|监控|モニタ
        Giải phóng RAM|Free up RAM|释放内存|メモリを解放
        Giải phóng dung lượng ổ đĩa|Free up disk space|释放磁盘空间|ディスク容量を空ける
        Gỡ %@?|Uninstall %@?|卸载 %@？|%@ をアンインストールしますか？
        Gỡ app|Uninstall|卸载|削除
        Gỡ ứng dụng|Uninstall|卸载应用|アンインストール
        Khi tìm kiếm thiếu kết quả · máy bận vài chục phút|When search misses results · keeps the Mac busy for a while|搜索结果缺失时使用 · 会占用电脑一段时间|検索結果が欠けるとき · しばらく負荷がかかります
        Khác|Other|其他|その他
        Không có dữ liệu đi kèm trong Thư viện|No app data in the Library|资源库中没有附带数据|ライブラリに関連データはありません
        Không thể quay lại các thời điểm này từ snapshot cục bộ.|You can no longer go back to these points from local snapshots.|将无法再从本地快照恢复到这些时间点。|ローカルスナップショットからこれらの時点に戻れなくなります。
        Không thể tải lại bản build cũ để nộp hoặc symbolicate crash.|Old builds can no longer be submitted or used to symbolicate crashes.|将无法再提交旧版本或用其符号化崩溃日志。|古いビルドの提出やクラッシュのシンボル化ができなくなります。
        Không tìm thấy gì|Nothing Found|未找到内容|見つかりませんでした
        Không xác minh được ứng dụng.|Could not verify the app.|无法验证该应用。|アプリを確認できませんでした。
        Khởi động lại Dock|Restart the Dock|重启程序坞|Dock を再起動
        Kiểm tra ~/Library/Preferences, chuyển tệp hỏng vào Thùng rác|Checks ~/Library/Preferences and moves broken files to the Trash|检查 ~/Library/Preferences，将损坏的文件移到废纸篓|~/Library/Preferences を確認し、壊れたファイルをゴミ箱へ
        Làm mới|Refresh|刷新|更新
        Làm mới DNS|Refresh DNS|刷新 DNS|DNS を更新
        Làm mới Quick Look|Refresh Quick Look|刷新快速查看|Quick Look を更新
        Làm mới bộ nhớ đệm và dịch vụ của macOS|Refresh macOS caches and services|刷新 macOS 的缓存和服务|macOS のキャッシュとサービスを更新
        Lâu không dùng|Least Used|最久未用|使っていない順
        Lập lại chỉ mục Spotlight|Rebuild Spotlight index|重建聚焦索引|Spotlight インデックスを再作成
        Mã thoát %d|Exit code %d|退出码 %d|終了コード %d
        Mặc định|Defaults|默认|デフォルト
        Mục lớn|Large items|大型项目|大きな項目
        Phân tích ổ đĩa|Disk Explorer|磁盘分析|ディスク解析
        Simulator sẽ mất toàn bộ ứng dụng và dữ liệu đã cài.|Simulators lose every installed app and its data.|模拟器将丢失所有已安装的应用及其数据。|シミュレータのアプリとデータはすべて失われます。
        Snapshot Time Machine|Time Machine snapshots|时间机器快照|Time Machine スナップショット
        Snapshot Time Machine cục bộ|Local Time Machine snapshots|本地时间机器快照|ローカル Time Machine スナップショット
        Swap|Swap|交换|スワップ
        Swap %@ · máy đang dùng ổ đĩa thay RAM|Swap %@ · the Mac is using disk in place of RAM|交换 %@ · 正在用磁盘代替内存|スワップ %@ · RAM の代わりにディスクを使用中
        Sửa Dock, Launchpad hoặc Mission Control bị treo|Fixes a stuck Dock, Launchpad or Mission Control|修复卡住的程序坞、启动台或调度中心|固まった Dock・Launchpad・Mission Control を修復
        Sửa danh sách Mở bằng bị trùng hoặc biểu tượng sai · mất khoảng một phút|Fixes duplicate Open With entries or wrong icons · takes about a minute|修复重复的打开方式或错误图标 · 约需一分钟|重複した「このアプリで開く」や誤ったアイコンを修復 · 約 1 分
        Sửa tệp cài đặt hỏng|Repair broken preferences|修复损坏的偏好设置|壊れた設定ファイルを修復
        Thanh bên|Sidebar|边栏|サイドバー
        Hiện hoặc ẩn thanh bên|Show or hide the sidebar|显示或隐藏边栏|サイドバーの表示・非表示
        Thiết bị Simulator|Simulator devices|模拟器设备|シミュレータデバイス
        Thoát ứng dụng trước khi dọn|Quit the app before cleaning|清理前请退出应用|削除前にアプリを終了
        Thêm thư mục khác chứa dự án của bạn.|Add another folder that holds your projects.|添加其他存放项目的文件夹。|プロジェクトのある別のフォルダを追加してください。
        Thêm thư mục…|Add Folder…|添加文件夹…|フォルダを追加…
        Thư mục nhà|Home|个人文件夹|ホーム
        Thư viện|Library|资源库|ライブラリ
        Toàn ổ đĩa|Whole Disk|整个磁盘|ディスク全体
        Trạng thái cửa sổ đã lưu hơn 30 ngày của các ứng dụng|Saved window state of apps, older than 30 days|应用保存超过 30 天的窗口状态|30 日以上前に保存されたアプリのウインドウ状態
        Tên|Name|名称|名前
        Tìm thấy %@ có thể dọn|Found %@ to clean|找到 %@ 可清理|%@ を削除できます
        Tìm thứ có thể dọn|Find What Can Go|查找可清理内容|削除できるものを探す
        Tìm ứng dụng|Search apps|搜索应用|アプリを検索
        Tính lại|Measure again|重新计算|再計算
        Tối ưu|Optimize|优化|最適化
        Vị trí|Location|位置|場所
        Xcode tự tạo lại khi build|Xcode recreates it on the next build|Xcode 会在下次构建时重新生成|次のビルドで Xcode が再作成
        Xem dung lượng và dữ liệu ứng dụng để lại trong Thư viện.|See its size and the data it keeps in the Library.|查看大小以及它在资源库中留下的数据。|サイズとライブラリに残すデータを確認できます。
        Xoá|Delete|删除|削除
        Xoá %d thư mục (%@)?|Delete %d folders (%@)?|删除 %d 个文件夹（%@）？|%d 個のフォルダ（%@）を削除しますか？
        Xoá bộ nhớ đệm DNS khi trang web không vào được sau khi đổi mạng|Clears the DNS cache when sites stop loading after a network change|更换网络后网站打不开时清除 DNS 缓存|ネットワーク変更後にサイトが開かないとき DNS キャッシュを消去
        Xoá bộ nhớ đệm ổ đĩa trong RAM|Drops the disk cache held in RAM|清除内存中的磁盘缓存|メモリ内のディスクキャッシュを消去
        Xoá vĩnh viễn mọi thứ trong Thùng rác|Permanently deletes everything in the Trash|永久删除废纸篓中的所有内容|ゴミ箱の中身をすべて完全に削除
        Xoá ảnh xem trước và biểu tượng đã lưu, sửa ảnh thu nhỏ sai|Clears saved previews and icons, fixes wrong thumbnails|清除已保存的预览和图标，修复错误的缩略图|保存されたプレビューとアイコンを消去し、誤ったサムネールを修正
        Xây lại Launch Services|Rebuild Launch Services|重建 Launch Services|Launch Services を再構築
        có thể giải phóng|can be freed|可释放|解放可能
        macOS sẽ hỏi mật khẩu quản trị.|macOS will ask for an administrator password.|macOS 会要求输入管理员密码。|macOS が管理者パスワードを求めます。
        macOS tự xoá khi thiếu chỗ; xoá ngay cần mật khẩu|macOS removes them when space runs low; removing now needs a password|空间不足时 macOS 会自动删除；立即删除需要密码|容量不足時に macOS が削除します。今すぐ削除するにはパスワードが必要
        node_modules, build, target, .venv… trong thư mục dự án|node_modules, build, target, .venv… in project folders|项目文件夹中的 node_modules、build、target、.venv…|プロジェクト内の node_modules、build、target、.venv…
        sẽ được chuyển vào Thùng rác|go to the Trash|将移到废纸篓|ゴミ箱に移動されます
        trống|free|可用|空き
        và %d mục nhỏ hơn|and %d smaller items|以及 %d 个较小的项目|ほか %d 個の小さな項目
        Áp lực|Pressure|压力|負荷
        không xoá được một số file|some files could not be removed|部分文件无法删除|一部のファイルを削除できませんでした
        Không chạy được lệnh quản trị.|Could not run the administrator command.|无法运行管理员命令。|管理者コマンドを実行できませんでした。
        Không mất dữ liệu. Máy có thể hơi chậm lúc đầu.|No data is lost. The Mac may feel slower at first.|不会丢失数据。电脑起初可能稍慢。|データは失われません。最初は少し遅く感じることがあります。
        Không hỏi mật khẩu cho lệnh này|Don't ask for a password for this|此操作不再询问密码|この操作でパスワードを求めない
        Cho phép riêng lệnh purge chạy không cần mật khẩu. Chỉ hỏi mật khẩu một lần khi bật hoặc tắt.|Lets only the purge command run without a password. Asks once when turning this on or off.|仅允许 purge 命令无需密码运行。开启或关闭时询问一次密码。|purge コマンドだけをパスワードなしで実行できるようにします。オン・オフ時に一度だけパスワードを求めます。
        Xong|Done|完成|完了
        %d mục đã dọn|%d items cleaned|已清理 %d 项|%d 項目を削除しました
        %d mục không dọn được|%d items could not be cleaned|%d 项无法清理|%d 項目を削除できませんでした
        Dọn RAM không cần mật khẩu?|Clean RAM without a password?|无需密码清理内存？|パスワードなしでメモリを解放しますか？
        Lệnh purge cần quyền quản trị nên macOS hỏi mật khẩu mỗi lần. Cho phép thì chỉ nhập mật khẩu lần này; sau đó chỉ riêng lệnh purge chạy không cần mật khẩu. Có thể tắt lại trong mục Dọn RAM.|purge needs administrator rights, so macOS asks for your password every time. Allow it to enter the password only this once; after that only the purge command runs without a password. You can turn this off again under Free RAM.|purge 需要管理员权限，因此 macOS 每次都会询问密码。允许后只需输入这一次密码；之后仅 purge 命令无需密码运行。可在“释放内存”中关闭。|purge には管理者権限が必要なため、macOS は毎回パスワードを求めます。許可すると今回だけ入力すれば、以後は purge コマンドだけがパスワードなしで実行されます。「メモリ解放」でいつでもオフにできます。
        Cho phép|Allow|允许|許可
        Chỉ lần này|Just this once|仅此一次|今回のみ
        Không hỏi lại|Don't ask again|不再询问|今後確認しない
        %d/%d xong|%d/%d done|%d/%d 完成|%d/%d 完了
        Đang chạy…|Running…|正在运行…|実行中…
        Phân tích|Analyze|分析|解析
        Đóng|Close|关闭|閉じる
        Hoạt động|Activity|活动|アクティビティ
        Thông tin|Info|信息|情報
        Cả nhóm · %d tiến trình con|Whole group · %d child processes|整组 · %d 个子进程|グループ全体 · 子プロセス %d 個
        Không xoá được: %@|Could not remove: %@|无法删除：%@|削除できませんでした：%@
        Không chuyển được vào Thùng rác: %@|Could not move to the Trash: %@|无法移到废纸篓：%@|ゴミ箱に移動できませんでした：%@
        Đã tối ưu xong|Optimization finished|优化完成|最適化が完了しました
        %d tác vụ chưa chạy được|%d tasks could not run|%d 项任务未能运行|%d 件のタスクを実行できませんでした
        Đã huỷ|Cancelled|已取消|キャンセルしました
        Hoàn thành một phần|Partially completed|部分完成|一部完了
        Thất bại|Failed|失败|失敗
        Thay đổi RAM trống: %@|Change in free RAM: %@|可用内存变化：%@|空きメモリの変化：%@
        Ngoài thư mục dự án đã chọn.|Outside the selected project folders.|不在所选项目文件夹内。|選択したプロジェクトフォルダの範囲外です。
        Đã xoá %@ · Đã chuyển %@ vào Thùng rác|Deleted %@ · Moved %@ to the Trash|已删除 %@ · 已移到废纸篓 %@|%@ を削除 · %@ をゴミ箱に移動
        Thay đổi dung lượng trống: %@|Free space change: %@|可用空间变化：%@|空き容量の変化：%@
        Cảnh báo theo ứng dụng|Per-app alerts|按应用提醒|アプリごとに警告
        Đang mở, hãy thoát trước khi dọn|Open; quit it before cleaning|正在运行，请先退出再清理|起動中です。終了してから削除してください
        Đang quét…|Scanning…|正在扫描…|スキャン中…
        Đang theo dõi|Monitoring|正在监控|監視中
        Đang tìm…|Searching…|正在查找…|検索中…
        Đang tính dung lượng…|Measuring…|正在计算大小…|サイズを計算中…
        Đang đọc danh sách ứng dụng…|Reading apps…|正在读取应用列表…|アプリを読み込み中…
        Đã giải phóng %@ · %d mục|Freed %@ · %d items|已释放 %@ · %d 项|%@ を解放 · %d 項目
        Đã gỡ %@ · %@ vào Thùng rác|Removed %@ · %@ to the Trash|已卸载 %@ · %@ 移到废纸篓|%@ を削除 · %@ をゴミ箱へ
        Ứng dụng của macOS không gỡ được|macOS apps cannot be removed|macOS 自带应用无法卸载|macOS のアプリは削除できません
        Ứng dụng và %d mục dữ liệu (%@) sẽ được chuyển vào Thùng rác. Ứng dụng đang mở sẽ được yêu cầu thoát.|The app and %d data items (%@) go to the Trash. If it is open, it is asked to quit.|应用及 %d 项数据（%@）将移到废纸篓。若应用正在运行，会请求其退出。|アプリと %d 個のデータ（%@）をゴミ箱に移動します。起動中のアプリには終了を求めます。
        Ứng dụng và dữ liệu trong các simulator|Apps and data inside simulators|模拟器中的应用和数据|シミュレータ内のアプリとデータ
        Ứng dụng đã gỡ|Removed apps|已删除的应用|削除済みのアプリ
        """
}
