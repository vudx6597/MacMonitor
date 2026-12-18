import Foundation

/// Maintenance tasks like `mo optimize`. Each one runs a fixed command; none takes user input.
public struct Tune: Identifiable, Hashable, Sendable {
    public let id: String, title: String, detail: String, icon: String
    /// Runs as root through the shared administrator session.
    public let admin: Bool
    public let recommended: Bool
    let command: String

    public static var all: [Tune] {
        [
            Tune(id: "quicklook", title: L("Làm mới Quick Look"), detail: L("Xoá ảnh xem trước và biểu tượng đã lưu, sửa ảnh thu nhỏ sai"),
                 icon: "eye", admin: false, recommended: true, command: "/usr/bin/qlmanage -r cache && /usr/bin/qlmanage -r"),
            Tune(id: "state", title: L("Dọn trạng thái cửa sổ cũ"), detail: L("Trạng thái cửa sổ đã lưu hơn 30 ngày của các ứng dụng"),
                 icon: "macwindow.on.rectangle", admin: false, recommended: true,
                 command: ""),
            Tune(id: "plist", title: L("Sửa tệp cài đặt hỏng"), detail: L("Kiểm tra ~/Library/Preferences, chuyển tệp hỏng vào Thùng rác"),
                 icon: "wrench.and.screwdriver", admin: false, recommended: true, command: ""),
            Tune(id: "launchservices", title: L("Xây lại Launch Services"), detail: L("Sửa danh sách Mở bằng bị trùng hoặc biểu tượng sai · mất khoảng một phút"),
                 icon: "square.grid.3x3", admin: false, recommended: false,
                 command: "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -gc && /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -r -f -domain local -domain system -domain user"),
            Tune(id: "dock", title: L("Khởi động lại Dock"), detail: L("Sửa Dock, Launchpad hoặc Mission Control bị treo"),
                 icon: "dock.rectangle", admin: false, recommended: false, command: "/usr/bin/killall Dock"),
            Tune(id: "dns", title: L("Làm mới DNS"), detail: L("Xoá bộ nhớ đệm DNS khi trang web không vào được sau khi đổi mạng"),
                 icon: "network", admin: true, recommended: true,
                 command: "/usr/bin/dscacheutil -flushcache && /usr/bin/killall -HUP mDNSResponder"),
            Tune(id: "purge", title: L("Giải phóng RAM"), detail: L("Xoá bộ nhớ đệm ổ đĩa trong RAM"),
                 icon: "memorychip", admin: true, recommended: true, command: "/usr/sbin/purge"),
            Tune(id: "periodic", title: L("Bảo trì định kỳ"), detail: L("Chạy các tác vụ dọn log hằng ngày, tuần, tháng của macOS"),
                 icon: "calendar.badge.clock", admin: true, recommended: false, command: "/usr/sbin/periodic daily weekly monthly"),
            Tune(id: "spotlight", title: L("Lập lại chỉ mục Spotlight"), detail: L("Khi tìm kiếm thiếu kết quả · máy bận vài chục phút"),
                 icon: "magnifyingglass", admin: true, recommended: false, command: "/usr/bin/mdutil -E /"),
        ]
    }

    public enum Outcome: Equatable, Sendable {
        case success, cancelled, failed(String)

        public var error: String? {
            switch self {
            case .success: nil
            case .cancelled: L("Đã huỷ")
            case .failed(let message): message
            }
        }
    }

    public struct Report: Sendable {
        public var results = [String: Outcome]()
        public var disk = DiskResult()
    }

    public static func run(_ tasks: [Tune]) async -> Report {
        await Task.detached(priority: .userInitiated) {
            await run(tasks, administrator: runAsAdministrator)
        }.value
    }

    static func run(_ tasks: [Tune], library: String = Disk.library,
                    clean: ([DiskTarget]) async -> DiskResult = { await Disk.clean($0) },
                    space: () -> Int64? = Disk.freeSpace,
                    administrator: (String) async throws -> Void) async -> Report {
        var report = Report()
        let before = space()
        for t in tasks where !t.admin {
            do {
                if t.id == "plist" || t.id == "state" {
                    let state = t.id == "state"
                    let folder = library + (state ? "Saved Application State" : "Preferences")
                    let targets = try fileTargets(in: folder, state: state)
                    let result = await clean(targets)
                    report.disk.removed += result.removed
                    report.disk.removedBytes += result.removedBytes
                    report.disk.trashBytes += result.trashBytes
                    report.disk.errors += result.errors
                    if !result.errors.isEmpty { throw Failure(result.errors.joined(separator: "\n")) }
                } else {
                    try shell(t.command)
                }
                report.results[t.id] = .success
            } catch { report.results[t.id] = .failed(error.localizedDescription) }
        }
        // Separate calls keep each exit status. After cancellation, do not prompt again.
        var cancelled = false
        for t in tasks where t.admin {
            if cancelled { report.results[t.id] = .cancelled; continue }
            do {
                try await administrator(t.command)
                report.results[t.id] = .success
            } catch is Cancelled {
                cancelled = true
                report.results[t.id] = .cancelled
            } catch { report.results[t.id] = .failed(error.localizedDescription) }
        }
        report.disk.recordChange(from: before, to: space())
        return report
    }

    static func shell(_ command: String) throws {
        let p = Process(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", command]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = err
        try p.run()
        let data = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        // killall exits 1 when nothing matched; that is not a failure here.
        guard p.terminationStatus == 0 || (command == "/usr/bin/killall Dock" && p.terminationStatus == 1) else {
            let reason = String(decoding: data, as: UTF8.self).split(separator: "\n").last.map(String.init) ?? ""
            throw Failure(reason.isEmpty ? String(format: L("Mã thoát %d"), p.terminationStatus) : reason)
        }
    }

    /// Capture identity before inspecting contents. Disk.clean verifies it and the app again.
    static func fileTargets(in folder: String, state: Bool) throws -> [DiskTarget] {
        let names: [String]
        do { names = try Disk.fm.contentsOfDirectory(atPath: folder) }
        catch let e as CocoaError where state && e.code == .fileReadNoSuchFile { return [] }
        let suffix = state ? ".savedState" : ".plist"
        var targets = [DiskTarget]()
        for name in names where name.hasSuffix(suffix) {
            let path = folder + "/" + name
            guard let stamp = FileStamp(path), Disk.safe(path, root: folder) else { continue }
            if state {
                guard stamp.type == S_IFDIR, Disk.old(path, days: 30) else { continue }
            } else {
                // Private preferences that cannot be read aren't evidence of corruption.
                guard stamp.type == S_IFREG, stamp.size > 0, let data = Disk.fm.contents(atPath: path),
                      (try? PropertyListSerialization.propertyList(from: data, format: nil)) == nil else { continue }
            }
            targets.append(DiskTarget(id: path, label: name, size: Disk.measure(path), recent: false,
                                      kind: state ? .delete : .trash, root: folder,
                                      apps: [String(name.dropLast(suffix.count))], days: state ? 30 : 0,
                                      stamp: stamp, project: false, keepNewest: false, special: false))
        }
        return targets
    }
}

/// One entry of the disk explorer (like `mo analyze`).
public struct DiskNode: Identifiable, Hashable, Sendable {
    public let path: String, name: String, size: Int64, folder: Bool
    let stamp: FileStamp
    public var id: String { path }

    /// The children of a folder with their sizes, largest first. Folders are measured in parallel.
    public static func children(of path: String) async -> [DiskNode] {
        guard !Task.isCancelled else { return [] }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
        return await withTaskGroup(of: DiskNode?.self) { group in
            var pending = names[...]
            func next() {
                guard !Task.isCancelled, let n = pending.popFirst() else { return }
                group.addTask(priority: .utility) {
                    await DiskReads.shared.run {
                        let p = path == "/" ? "/" + n : path + "/" + n
                        guard let stamp = FileStamp(p) else { return nil }
                        return DiskNode(path: p, name: n, size: Disk.measure(p), folder: stamp.type == S_IFDIR,
                                        stamp: stamp)
                    } ?? nil
                }
            }
            for _ in 0..<DiskReads.limit { next() }
            var nodes = [DiskNode]()
            for await node in group {
                guard !Task.isCancelled else { return [] }
                if let node { nodes.append(node) }
                next()
            }
            return nodes.sorted { $0.size > $1.size }
        }
    }

    /// Items the explorer may move to the Trash (recoverable): anything the user owns inside
    /// the home folder, except the standard folders themselves and protected data.
    public var removable: Bool { DiskNode.removable(path) }

    func unchangedAndUnused(_ processes: [Item]) -> Bool {
        !processes.contains { $0.path == path || $0.path.hasPrefix(path + "/") } && stamp.matches(path)
    }

    public func moveToTrash() async throws {
        let rows = try snapshot()
        try Task.checkCancellation()
        guard removable, unchangedAndUnused(rows) else {
            throw Failure(L("Tệp đã thay đổi hoặc vẫn đang được sử dụng. Chưa xoá."))
        }
        try Disk.fm.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
    }

    static func removable(_ path: String) -> Bool {
        guard path.hasPrefix(home + "/"), path.rangeOfCharacter(from: .controlCharacters) == nil,
              !path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }) else { return false }
        let parts = path.dropFirst(home.count + 1).split(separator: "/").map { $0.lowercased() }
        guard !parts.isEmpty else { return false }
        let standard = ["library", "documents", "desktop", "downloads", "pictures", "movies", "music", "applications", "public"]
        if parts.count == 1 && standard.contains(parts[0]) { return false }
        if [".ssh", ".gnupg", ".aws", ".trash"].contains(parts[0]) { return false }
        if parts[0] == "library" {
            guard parts.count >= 3 else { return false }
            if ["mobile documents", "keychains", "containers", "group containers", "cloudstorage", "mail", "messages"]
                .contains(parts[1]) { return false }
        }
        if parts.contains(where: { $0.hasSuffix(".photoslibrary") }) && !parts.last!.hasSuffix(".photoslibrary") { return false }
        return Disk.physical(path)
    }
}
