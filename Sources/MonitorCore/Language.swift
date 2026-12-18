import Foundation

// Same scheme as TrackFlow: the Vietnamese text is the key, one row per string,
// columns vi | en | zh-Hans | ja. Saved settings never contain translated text.
public enum Language {
    public static let codes = ["vi", "en", "zh-Hans", "ja"]
    public static let names = ["Tiếng Việt", "English", "简体中文", "日本語"]
    public static var current = preferred()

    public static func preferred() -> Int {
        if let saved = UserDefaults.standard.string(forKey: "interfaceLanguage"),
           let index = codes.firstIndex(of: saved) {
            return index
        }
        let code = Locale.preferredLanguages.first ?? "en"
        if code.hasPrefix("zh") { return 2 }
        return codes.firstIndex { code.hasPrefix($0) } ?? 1
    }

    public static let strings: [String: [String]] = {
        var result = [String: [String]]()
        for line in table.split(separator: "\n") {
            let columns = line.components(separatedBy: "|")
            precondition(columns.count == 4 && result[columns[0]] == nil, "bad row: \(line)")
            result[columns[0]] = columns
        }
        return result
    }()

    static let table = """
        %@ %@ (PID %d)?|%@ %@ (PID %d)?|%@ %@（PID %d）？|%@ %@（PID %d）？
        %@ chưa thoát sau %d giây.|%@ did not quit after %d seconds.|%@ 在 %d 秒后仍未退出。|%@ は %d 秒経っても終了しませんでした。
        %d cảnh báo|%d warnings|%d 个警告|%d 件の警告
        %d lõi · toàn máy|%d cores · whole Mac|%d 核 · 整机|%d コア · Mac 全体
        %d tiến trình con, kể cả tiến trình đang ẩn|%d child processes, hidden ones included|%d 个子进程（含隐藏的进程）|%d 個の子プロセス（非表示を含む）
        %d tiến trình con|%d child processes|%d 个子进程|%d 個の子プロセス
        Cả nhóm|Whole Group|整组|グループ全体
        Dạng cây: CPU, RAM và đĩa của dòng cha là tổng cả nhóm|Tree: a parent's CPU, RAM and disk include its whole group|树状：父进程的 CPU、内存和磁盘为整组总和|ツリー：親の CPU・RAM・ディスクはグループ全体の合計
        Riêng tiến trình: %@ · Cả nhóm (%d tiến trình con): %@|This process: %@ · Whole group (%d child processes): %@|仅此进程：%@ · 整组（%d 个子进程）：%@|このプロセス：%@ · グループ全体（子プロセス %d 個）：%@
        %d tiến trình|%d processes|%d 个进程|%d 個のプロセス
        Buộc dừng và xoá|Force Stop and Delete|强制停止并删除|強制停止して削除
        Buộc dừng|Force Stop|强制停止|強制停止
        Bỏ qua cảnh báo về nguồn gốc, mạng và tự khởi động. Vẫn cảnh báo CPU/RAM. Hết hiệu lực nếu tệp đổi nhà phát triển hoặc nội dung (khi chưa ký).|Ignores origin, network and launch-at-startup warnings. CPU and RAM warnings stay. Expires if the developer changes, or the file changes when unsigned.|忽略来源、网络和自动启动警告，仍保留 CPU/RAM 警告。如果开发者变化或未签名文件内容变化，将自动失效。|出所・ネットワーク・自動起動の警告を無視します。CPU/RAM の警告は残ります。開発元が変わるか、未署名ファイルの内容が変わると無効になります。
        Bộ nhớ ảo|Virtual Memory|虚拟内存|仮想メモリ
        CPU cao|High CPU|CPU 占用高|CPU 使用率が高い
        CPU tối thiểu|Minimum CPU|CPU 下限|CPU の下限
        CPU và RAM cao|High CPU and RAM|CPU 和内存占用高|CPU とメモリが高い
        CPU ≥ %d%% hoặc RAM ≥ %d MB|CPU ≥ %d%% or RAM ≥ %d MB|CPU ≥ %d%% 或内存 ≥ %d MB|CPU ≥ %d%% または RAM ≥ %d MB
        Chi tiết|Inspector|详细信息|詳細
        Chuyển vào Thùng rác sau khi dừng:|Moves to the Trash after stopping:|停止后移到废纸篓：|停止後にゴミ箱へ移動：
        Chưa có cảnh báo|No warnings|无警告|警告なし
        Chưa công chứng|Not notarized|未经公证|公証なし
        Chưa dùng swap|No swap in use|未使用交换空间|スワップ未使用
        Chạy từ Downloads, chưa xác minh được nhà phát triển|Runs from Downloads with no verified developer|从“下载”运行，开发者未验证|ダウンロードから実行、開発元を確認できません
        Chạy từ thư mục tạm|Runs from a temporary folder|从临时文件夹运行|一時フォルダから実行
        Chỉ hiện tiến trình có cảnh báo|Show only processes with warnings|仅显示有警告的进程|警告のあるプロセスのみ表示
        Chỉ xem|View only|仅查看|表示のみ
        Chọn tiến trình|Select a Process|选择进程|プロセスを選択
        Chữ ký|Signature|签名|署名
        Cảnh báo|Warnings|警告|警告
        Cần kiểm tra thêm|Needs review|需要检查|要確認
        Cập nhật mỗi 5 giây|Updates every 5 seconds|每 5 秒更新|5 秒ごとに更新
        Cổng mạng|Network Ports|网络端口|ネットワークポート
        Cổng|Ports|端口|ポート
        Dạng cây|Tree|树状|ツリー
        Dừng và xoá|Stop and Delete|停止并删除|停止して削除
        Dừng và xoá…|Stop and Delete…|停止并删除…|停止して削除…
        Dừng|Stop|停止|停止
        Dữ liệu chưa lưu có thể bị mất.|Unsaved data may be lost.|未存储的数据可能会丢失。|保存していないデータは失われる可能性があります。
        Hiện hoặc ẩn chi tiết|Show or hide the inspector|显示或隐藏详细信息|詳細の表示／非表示
        Hiện trong Finder|Show in Finder|在访达中显示|Finder に表示
        Huỷ|Cancel|取消|キャンセル
        Không cho xoá tệp này để bảo vệ hệ thống và công cụ dùng chung.|Deleting this file is blocked to protect the system and shared tools.|为保护系统和共享工具，不允许删除此文件。|システムと共有ツールを守るため、このファイルは削除できません。
        Không có chữ ký|Unsigned|无签名|署名なし
        Không có cảnh báo|No warnings|无警告|警告なし
        Không có tiến trình nào có dấu hiệu cần kiểm tra.|No process shows signs that need review.|没有需要检查的进程。|確認が必要なプロセスはありません。
        Không xác minh được tệp.|The file could not be verified.|无法验证文件。|ファイルを確認できませんでした。
        Không đọc được chữ ký|Signature unavailable|无法读取签名|署名を読み取れません
        Không đọc được cổng mạng lần này|Network ports unavailable this time|本次无法读取网络端口|今回はネットワークポートを読み取れませんでした
        Không đọc được danh sách tiến trình.|Could not read the process list.|无法读取进程列表。|プロセス一覧を読み取れませんでした。
        Kiểm tra lý do trước khi dừng. Cảnh báo chưa đủ để kết luận có mã độc.|Review the reasons before stopping. A warning alone does not mean malware.|停止前请查看原因。仅凭警告不能断定是恶意软件。|停止する前に理由を確認してください。警告だけではマルウェアとは断定できません。
        Ký ad-hoc hoặc chữ ký không hợp lệ|Ad-hoc or invalid signature|临时签名或签名无效|アドホック署名または無効な署名
        Lý do|Reasons|原因|理由
        Mọi thứ ổn|All Clear|一切正常|問題なし
        Mở MacMonitor|Open MacMonitor|打开 MacMonitor|MacMonitor を開く
        Mở cổng mạng ngoài localhost:|Open to the network on|对外开放端口|外部に公開中のポート：
        Ngoài Apple|Non-Apple|非 Apple|Apple 以外
        Ngôn ngữ|Language|语言|言語
        Ngưỡng cảnh báo|Warning Thresholds|警告阈值|警告のしきい値
        PID %d vẫn chạy sau khi buộc dừng.|PID %d is still running after Force Stop.|强制停止后 PID %d 仍在运行。|強制停止後も PID %d が実行中です。
        Phạm vi|Scope|范围|範囲
        Quét lại ngay (⌘R)|Scan now (⌘R)|立即扫描 (⌘R)|今すぐスキャン (⌘R)
        Quét lại|Scan Now|立即扫描|今すぐスキャン
        RAM cao|High RAM|内存占用高|メモリ使用量が多い
        RAM tối thiểu|Minimum RAM|内存下限|RAM の下限
        Thoát|Quit|退出|終了
        Thông báo khi có cảnh báo mới|Notify about new warnings|有新警告时通知|新しい警告を通知
        Tin cậy ứng dụng này|Trust this app|信任此应用|このアプリを信頼
        Tiến trình bị kết thúc ngay.|The process ends immediately.|进程将立即结束。|プロセスはすぐに終了します。
        Tiến trình chưa thoát sau khi được yêu cầu dừng. Buộc dừng sẽ kết thúc ngay và dữ liệu chưa lưu sẽ mất.|The process did not quit when asked. Force Stop ends it now and unsaved data will be lost.|进程在收到停止请求后仍未退出。强制停止会立即结束它，未存储的数据将丢失。|停止を求めてもプロセスが終了しませんでした。強制停止するとすぐに終了し、保存していないデータは失われます。
        Tiến trình đã thay đổi hoặc được bảo vệ.|The process changed or is protected.|进程已变化或受保护。|プロセスが変わったか、保護されています。
        Tiến trình|Process|进程|プロセス
        Tiếp tục|Resume|继续|再開
        Tuỳ chọn|Options|选项|オプション
        Tên, PID hoặc đường dẫn|Name, PID or path|名称、PID 或路径|名前、PID、パス
        Tạm dừng|Pause|暂停|一時停止
        Tệp hoặc thư mục làm việc nằm trong Thùng rác|File or working folder is in the Trash|文件或工作文件夹位于废纸篓中|ファイルまたは作業フォルダがゴミ箱にあります
        Tệp đã thay đổi hoặc vẫn đang được sử dụng. Chưa xoá.|The file changed or is still in use. Nothing was deleted.|文件已变化或仍在使用，未删除。|ファイルが変更されたか使用中のため、削除していません。
        Tự khởi động (%@), chưa xác minh được nhà phát triển|Launches at startup (%@) with no verified developer|自动启动 (%@)，开发者未验证|自動起動 (%@)、開発元を確認できません
        Tự khởi động|Launch at Startup|自动启动|自動起動
        Xuất CSV…|Export CSV…|导出 CSV…|CSV を書き出す…
        Xuất JSON…|Export JSON…|导出 JSON…|JSON を書き出す…
        Xếp tiến trình con dưới tiến trình cha|Nest child processes under their parent|将子进程放在父进程下|子プロセスを親プロセスの下に表示
        cha|parent|父进程|親
        trên %@ · Nén %@|of %@ · Compressed %@|共 %@ · 已压缩 %@|/ %@ · 圧縮 %@
        Đang dùng đĩa thay RAM|Using disk in place of RAM|正在用磁盘代替内存|スワップ使用中
        Đang lấy mẫu…|Sampling…|正在采样…|サンプリング中…
        Đang xử lý…|Working…|正在处理…|処理中…
        Đã chuyển %@ vào Thùng rác|Moved %@ to the Trash|已将 %@ 移到废纸篓|%@ をゴミ箱に移動しました
        Đã chạy|Uptime|运行时间|稼働時間
        Đã công chứng|Notarized|已公证|公証済み
        Đã dừng %@|Stopped %@|已停止 %@|%@ を停止しました
        Đã tin cậy|Trusted|已信任|信頼済み
        Đã tạm dừng|Paused|已暂停|一時停止中
        Đã xuất %d tiến trình vào %@|Exported %d processes to %@|已将 %d 个进程导出到 %@|%d 個のプロセスを %@ に書き出しました
        Đã ẩn tiến trình của Apple · CPU tiến trình: 100%% = một lõi (máy có %d lõi)|Apple processes hidden · Process CPU: 100%% = one core (this Mac has %d)|已隐藏 Apple 进程 · 进程 CPU：100%% = 一个核心（本机 %d 核）|Apple のプロセスを非表示 · プロセスの CPU：100%% = 1 コア（この Mac は %d コア）
        Đĩa|Disk|磁盘|ディスク
        Đường dẫn|Path|路径|パス
        Ổ đĩa trống|Free Disk|磁盘可用|ディスク空き
        Ổ đĩa|Disk|磁盘|ディスク
        Ứng dụng có giao diện sẽ được yêu cầu thoát như khi bấm ⌘Q.|Apps are asked to quit, as with ⌘Q.|带界面的应用会像按 ⌘Q 一样被请求退出。|画面のあるアプリには ⌘Q と同じように終了を求めます。
        """
}

public func L(_ key: String) -> String { Language.strings[key]?[Language.current] ?? key }
