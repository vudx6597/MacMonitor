import AppKit
import Probe

// Cleanup categories are adapted from Mole (github.com/tw93/mole, GPL-3.0) and re-implemented here.

public enum CleanSection: Int, CaseIterable, Sendable {
    case system, browsers, apps, developer, leftovers, large, trash
    public var title: String {
        switch self {
        case .system: L("Hệ thống")
        case .browsers: L("Trình duyệt")
        case .apps: L("Ứng dụng")
        case .developer: L("Lập trình")
        case .leftovers: L("Ứng dụng đã gỡ")
        case .large: L("Mục lớn")
        case .trash: L("Thùng rác")
        }
    }
}

public struct CleanCategory: Identifiable, Sendable {
    public let id: String, title: String, detail: String, icon: String
    public let section: CleanSection
    /// Selected after a scan without asking.
    public let automatic: Bool
    /// Shown before cleaning when this category is selected.
    public var warning: String?
    /// Cannot be read without Full Disk Access.
    public var needsAccess = false
    public var targets: [DiskTarget] = []
    public var errors: [String] = []
    public var size: Int64 { targets.reduce(0) { $0 + $1.size } }
    public var automaticIDs: [String] {
        guard automatic, section != .large else { return [] }
        return targets.filter { !$0.recent && $0.kind == .delete }.map(\.id)
    }
}

/// A scan describes this particular file, not whatever later occupies the path.
struct FileStamp: Hashable, Sendable {
    let device: dev_t, inode: ino_t, type: mode_t, size: Int64
    let modified: time_t, changed: time_t
    private let modifiedNS: Int, changedNS: Int

    init?(_ path: String) {
        var s = stat()
        guard lstat(path, &s) == 0, s.st_mode & S_IFMT != S_IFLNK else { return nil }
        self.init(s)
    }

    init(_ s: stat) {
        device = s.st_dev
        inode = s.st_ino
        type = s.st_mode & S_IFMT
        size = s.st_size
        modified = s.st_mtimespec.tv_sec
        modifiedNS = s.st_mtimespec.tv_nsec
        changed = s.st_ctimespec.tv_sec
        changedNS = s.st_ctimespec.tv_nsec
    }

    func matches(_ path: String) -> Bool { FileStamp(path) == self }
}

public struct DiskTarget: Identifiable, Sendable {
    public enum Kind: Sendable {
        /// Deleted for good through the C walker.
        case delete
        /// Moved to the Trash (leftovers of removed apps can be put back).
        case trash
        /// Root-owned file, deleted after one administrator prompt.
        case admin
        /// Local Time Machine snapshot, deleted with tmutil (administrator).
        case snapshot
    }
    public let id: String
    /// Short name for the list; the full path is `id`.
    public let label: String
    public fileprivate(set) var size: Int64
    /// Changed within the last week: listed but not selected automatically.
    public let recent: Bool
    public let kind: Kind
    let root: String
    var apps: [String]
    let days: Int
    var stamp: FileStamp?
    let project: Bool, keepNewest: Bool, special: Bool
    var leftoverID: String?
}

public struct DiskResult: Sendable {
    public var removedBytes: Int64 = 0, trashBytes: Int64 = 0
    public var freeSpaceChange: Int64?
    public var removed = 0
    public var errors = [String]()

    public fileprivate(set) var removedIDs = Set<String>()
    public fileprivate(set) var retryIDs = Set<String>()

    /// Only failed paths need another measurement. Never transfer a selection to a replacement.
    public func updating(_ targets: [DiskTarget]) async -> [DiskTarget] {
        var updated = [DiskTarget]()
        for var t in targets where !removedIDs.contains(t.id) {
            if retryIDs.contains(t.id), t.kind != .snapshot {
                guard let old = t.stamp, let current = FileStamp(t.id),
                      current.device == old.device, current.inode == old.inode,
                      Disk.safe(t.id, root: t.root) else { continue }
                let path = t.id
                if let size = await DiskReads.shared.run({ Disk.measure(path) }) {
                    t.size = size
                    t.stamp = current
                }
            }
            updated.append(t)
        }
        return updated
    }

    mutating func recordChange(from before: Int64?, to after: Int64?) {
        if let before, let after { freeSpaceChange = after - before }
    }
}

public enum Disk {
    static let fm = FileManager.default
    static let cache = home + "/Library/Caches/"
    static let support = home + "/Library/Application Support/"
    static let library = home + "/Library/"
    public static let defaults = ["Projects", "Developer", "Code", "GitHub", "Workspace", "dev"]
        .map { home + "/" + $0 }.filter { fm.fileExists(atPath: $0) }
    private static let blocked = Set(
        "documents desktop downloads pictures movies music .ssh .gnupg .aws .claude .codex .gemini keychains suggestions mail .ollama ms-playwright cypress com.apple.e5rt.e5bundlecache com.spotify.client cookies history containers"
            .split(separator: " ").map(String.init) + [
                "mobile documents", "autosave information", "service worker",
                "local extension settings",
                "icloud drive", "cloudstorage", "extension state", "local storage", "indexeddb",
            ])

    // The application support tree is never a catch-all cache root.
    private static func cacheRoot(_ root: String) -> Bool {
        let parts = root.dropFirst(support.count).split(separator: "/").map(String.init)
        if parts == ["Google", "Chrome"] { return true }
        if parts.count == 4 {
            if parts.starts(with: ["Firefox", "Profiles"]) { return parts[3] == "cache2" }
            return parts.starts(with: ["Google", "Chrome"])
                && ["Code Cache", "GPUCache", "DawnCache", "GrShaderCache", "GraphiteDawnCache"]
                    .contains(parts[3])
        }
        if parts == ["MobileSync", "Backup"] { return true }
        guard parts.count == 2 else { return false }
        if ["Slack", "discord"].contains(parts[0]) { return parts[1] == "Cache" }
        return ["Code", "Cursor"].contains(parts[0])
            && ["Cache", "CachedData", "CachedExtensionVSIXs"].contains(parts[1])
    }

    /// Roots named on purpose whose own path contains a blocked word.
    private static let exempt = [
        cache + "Homebrew/downloads", home + "/.ollama/models",
        home + "/Library/Containers/com.docker.docker/Data",
    ]

    static func safe(_ path: String, root: String) -> Bool {
        guard root.hasPrefix("/"), root != "/", path.hasPrefix(root + "/"),
            !path.lowercased().hasPrefix("/system/"), !path.contains("//"),
            path.rangeOfCharacter(from: .controlCharacters) == nil
        else { return false }
        let allowed = exempt.first { path == $0 || path.hasPrefix($0 + "/") }?.count ?? 0
        var current = ""
        for part in path.split(separator: "/") {
            let key = part.lowercased()
            guard key != ".", key != "..",
                !blocked.contains(key) || current.count + 1 + part.count <= allowed,
                !key.hasSuffix(".photoslibrary"),
                ![
                    "com.apple.systempreferences", "com.apple.controlcenter", "com.apple.finder",
                    "com.apple.dock", "jetbrains",
                ].contains(where: key.hasPrefix)
            else { return false }
            current += "/" + part
            var info = stat()
            guard lstat(current, &info) == 0, info.st_mode & S_IFMT != S_IFLNK else { return false }
        }
        guard let resolved = realpath(path, nil) else { return false }
        defer { Darwin.free(resolved) }
        return String(cString: resolved) == path
    }

    public static func projectRoot(_ path: String) -> Bool {
        guard safe(path, root: home), !path.lowercased().hasPrefix(home.lowercased() + "/library/"),
            path.lowercased() != home.lowercased() + "/library", !path.hasPrefix(home + "/.")
        else { return false }
        return directory(path)
    }

    static func old(_ path: String, days: Int) -> Bool {
        guard days > 0 else { return true }
        guard let date = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        else { return false }
        return date.timeIntervalSinceNow < -Double(days) * 86400
    }

    static func directory(_ path: String) -> Bool {
        var s = stat()
        return lstat(path, &s) == 0 && s.st_mode & S_IFMT == S_IFDIR
    }

    static func marked(_ path: String) -> Bool {
        let dir = (path as NSString).deletingLastPathComponent
        let markers: [String]
        switch (path as NSString).lastPathComponent {
        case "node_modules", ".next", ".nuxt", "dist", ".turbo", ".parcel-cache", ".svelte-kit",
            ".angular", ".astro":
            markers = ["package.json"]
        case "target": markers = ["Cargo.toml", "pom.xml"]
        case ".build", "DerivedData": markers = ["Package.swift"]
        case "Pods": markers = ["Podfile"]
        case ".venv", "venv", "__pycache__", ".pytest_cache", ".mypy_cache", ".ruff_cache", ".tox":
            markers = ["pyproject.toml", "setup.py", "requirements.txt"]
        case ".gradle", "build": markers = ["build.gradle", "build.gradle.kts"]
        case ".dart_tool": markers = ["pubspec.yaml"]
        case "zig-out", ".zig-cache": markers = ["build.zig"]
        default: return false
        }
        return markers.contains { name in
            var s = stat()
            return lstat(dir + "/" + name, &s) == 0 && s.st_mode & S_IFMT == S_IFREG
        }
    }

    /// Bundle ids and names of running apps, plus executable names of this user's processes
    /// (Ollama, Docker and others run without a Dock icon).
    static func running(reuseSample: Bool = true) async throws -> Set<String> {
        let rows = try reuseSample ? ProcessSamples.shared.rows() : snapshot()
        var live = await MainActor.run {
            Set(NSWorkspace.shared.runningApplications.flatMap {
                [$0.bundleIdentifier, $0.localizedName].compactMap { $0?.lowercased() }
            })
        }
        let me = getuid()
        for row in rows where row.uid == me { live.insert(row.name.lowercased()) }
        return live
    }

    static func busy(_ apps: [String], _ live: Set<String>) -> Bool {
        apps.contains { app in
            let a = app.lowercased()
            return live.contains(a) || live.contains { $0.hasPrefix(a + ".") }
        }
    }

    static func versions(_ root: String) throws -> [String] {
        try fm.contentsOfDirectory(atPath: root).filter {
            !$0.hasPrefix(".") && directory(root + "/" + $0)
        }.sorted { $0.localizedStandardCompare($1) == .orderedDescending }
    }

    /// Measures, and with `deleting` removes, a candidate. `safe` checks the path once; the C
    /// walker then works relative to folder descriptors and never follows a link (see Probe.h),
    /// so nothing outside the candidate can be reached even if the tree changes meanwhile.
    static func walk(_ path: String, root: String, device: dev_t, deleting: Bool = false,
                     inode: ino_t = 0, special: Bool = false) throws -> Int64
    {
        try Task.checkCancellation()
        if path.lowercased().hasPrefix(support.lowercased()) {
            guard root.hasPrefix(support), cacheRoot(root) else { throw Failure(path) }
            if root == support + "Google/Chrome" {
                let name = path.dropFirst(root.count + 1).split(separator: "/").first
                guard ["ShaderCache", "GrShaderCache", "component_crx_cache"].contains(String(name ?? ""))
                else { throw Failure(path) }
            }
        }
        guard safe(path, root: root) else { throw Failure(path) }
        let parent = (path as NSString).deletingLastPathComponent
        let name = (path as NSString).lastPathComponent
        var size = TreeSize()
        let flags = Int32((deleting ? TREE_REMOVE : 0) | (special ? TREE_SPECIAL : 0))
        // Called from C on this thread, inside the scanning task, so it sees that task.
        let status = treeWalk(parent, name, UInt64(inode), Int32(bitPattern: UInt32(device)),
                              flags, { Task.isCancelled ? 1 : 0 }, &size)
        guard status == 0 else {
            let code = errno
            if code == ECANCELED { throw CancellationError() }
            let reason = String(cString: strerror(code))
            if deleting && size.bytes > 0 {
                throw Partial(freed: size.bytes,
                              errorDescription: path + " · " + L("không xoá được một số file") + " (" + reason + ")")
            }
            throw Failure(path + " · " + reason)
        }
        return size.bytes
    }

    /// Removal stopped part way: some files were locked, the rest is gone.
    struct Partial: LocalizedError {
        let freed: Int64
        let errorDescription: String?
    }

    /// Best-effort size, for things only measured (leftovers, the disk explorer).
    public static func measure(_ path: String) -> Int64 {
        var size = TreeSize()
        _ = treeMeasure(path, { Task.isCancelled ? 1 : 0 }, &size)
        return size.bytes
    }

    // MARK: Scan

    /// Collects targets for one category; `strict` measurement fails on sockets, which
    /// usually means an app is still using the folder.
    struct Collector {
        var category: CleanCategory
        let live: Set<String>
        /// Checked candidates, measured together by `done()`.
        private struct Pending: Sendable {
            let path: String, root: String, stamp: FileStamp, apps: [String], days: Int
            let kind: DiskTarget.Kind, label: String?, project: Bool, keepNewest: Bool, special: Bool
        }
        private var pending = [Pending]()

        init(category: CleanCategory, live: Set<String>) {
            self.category = category
            self.live = live
        }

        mutating func add(_ path: String, _ root: String, apps: [String] = [], days: Int = 0,
                          kind: DiskTarget.Kind = .delete, label: String? = nil, project: Bool = false,
                          keepNewest: Bool = false, special: Bool = false) {
            guard !Task.isCancelled, !Disk.busy(apps, live), Disk.safe(path, root: root),
                  Disk.old(path, days: days) else { return }
            guard let stamp = FileStamp(path) else { return }
            pending.append(Pending(path: path, root: root, stamp: stamp, apps: apps, days: days,
                                   kind: kind, label: label, project: project, keepNewest: keepNewest, special: special))
        }

        /// Measures the candidates a few at a time: the walk mostly waits on the disk, and an
        /// SSD answers several requests at once. Each runs in a child task, so cancelling the
        /// scan stops the C walkers too.
        func done() async -> CleanCategory {
            var category = category
            let items = pending
            let sizes = await withTaskGroup(of: (Int, Result<Int64, Error>).self) { group in
                var next = 0, out = [Int: Result<Int64, Error>]()
                func start() {
                    let i = next, t = items[i]
                    next += 1
                    group.addTask(priority: .utility) {
                        let size: Result<Int64, Error>? = await DiskReads.shared.run {
                            Result {
                                if t.kind == .trash { return Disk.measure(t.path) }
                                return try Disk.walk(t.path, root: t.root, device: t.stamp.device,
                                                     inode: t.stamp.inode, special: t.special)
                            }
                        }
                        return (i, size ?? .failure(CancellationError()))
                    }
                }
                while next < min(DiskReads.limit, items.count) && !Task.isCancelled { start() }
                for await (i, r) in group {
                    out[i] = r
                    if next < items.count && !Task.isCancelled { start() }
                }
                return out
            }
            for (i, t) in items.enumerated() {
                switch sizes[i] {
                case .success(let size)? where t.kind == .delete && !t.project && size < 16 * 1024:
                    break // an app just recreated it: nothing worth cleaning
                case .success(let size)?:
                    category.targets.append(DiskTarget(
                        id: t.path, label: t.label ?? (t.path as NSString).lastPathComponent, size: size,
                        recent: t.project && !Disk.old(t.path, days: 7), kind: t.kind, root: t.root, apps: t.apps,
                        days: t.days, stamp: t.stamp, project: t.project,
                        keepNewest: t.keepNewest, special: t.special,
                        leftoverID: category.section == .leftovers ? t.apps.first : nil))
                case .failure(let error)? where !(error is CancellationError):
                    category.errors.append(error.localizedDescription)
                default: break
                }
            }
            return category
        }

        /// Adds every entry inside `folder`, keeping the folder.
        mutating func contents(_ folder: String, apps: [String] = [], days: Int = 0,
                               special: Bool = false, skip: Set<String> = []) {
            guard !Disk.busy(apps, live), let names = try? Disk.fm.contentsOfDirectory(atPath: folder) else { return }
            for n in names where !skip.contains(n.lowercased()) && n != ".DS_Store" {
                add(folder + "/" + n, folder, apps: apps, days: days, special: special)
            }
        }
    }

    private static let browsers: [(String, String, String)] = [
        ("Safari", "com.apple.Safari", "com.apple.Safari"),
        ("Chrome", "Google/Chrome", "com.google.Chrome"),
        ("Brave", "BraveSoftware/Brave-Browser", "com.brave.Browser"),
        ("Edge", "com.microsoft.edgemac", "com.microsoft.edgemac"),
        ("Arc", "company.thebrowser.Browser", "company.thebrowser.Browser"),
        ("Vivaldi", "com.vivaldi.Vivaldi", "com.vivaldi.Vivaldi"),
        ("Opera", "com.operasoftware.Opera", "com.operasoftware.Opera"),
        ("Firefox", "Firefox", "org.mozilla.firefox"),
    ]

    static func appCaches(library: String, live: Set<String>, progress: @Sendable (String) -> Void = { _ in })
        async throws -> [CleanCategory]
    {
        let cache = library + "Caches/", support = library + "Application Support/"
        var result = [CleanCategory]()
        func start(_ title: String, _ detail: String, _ icon: String, _ section: CleanSection) -> Collector {
            progress(title)
            return Collector(category: CleanCategory(id: title, title: title, detail: detail, icon: icon,
                                                     section: section, automatic: true), live: live)
        }
        func finish(_ c: Collector) async throws {
            let category = await c.done()
            try Task.checkCancellation()
            // Only measurement can tell whether any cache survived the size cutoff.
            if !category.targets.isEmpty || !category.errors.isEmpty { result.append(category) }
        }

        for (name, folder, bundle) in browsers {
            var c = start(name, L("Chỉ cache, giữ lịch sử, mật khẩu và cookie"), "globe", .browsers)
            if busy([bundle], live) {
                c.category.errors.append(L("Đang mở, hãy thoát trước khi dọn"))
            } else {
                c.contents(cache + folder, apps: [bundle])
                if name == "Chrome" {
                    let base = support + "Google/Chrome"
                    for n in ["ShaderCache", "GrShaderCache", "component_crx_cache"] {
                        c.add(base + "/" + n, base, apps: [bundle])
                    }
                    for profile in (try? fm.contentsOfDirectory(atPath: base)) ?? []
                    where profile == "Default" || profile.hasPrefix("Profile ") || profile == "Guest Profile" {
                        for n in ["Code Cache", "GPUCache", "DawnCache", "GrShaderCache", "GraphiteDawnCache"] {
                            c.contents(base + "/" + profile + "/" + n, apps: [bundle])
                        }
                    }
                }
                if name == "Firefox" {
                    let base = support + "Firefox/Profiles"
                    for n in (try? fm.contentsOfDirectory(atPath: base)) ?? [] {
                        c.contents(base + "/" + n + "/cache2", apps: [bundle])
                    }
                }
            }
            try await finish(c)
        }

        for (name, bundle, paths) in [
            ("Slack", "com.tinyspeck.slackmacgap", [support + "Slack/Cache"]),
            ("Discord", "com.hnc.Discord", [support + "discord/Cache"]),
            ("Teams", "com.microsoft.teams2", [cache + "com.microsoft.teams2"]),
            ("Zoom", "us.zoom.xos", [cache + "us.zoom.xos"]),
            ("VS Code", "com.microsoft.VSCode", ["Cache", "CachedData", "CachedExtensionVSIXs"].map { support + "Code/" + $0 }),
            ("Cursor", "com.todesktop.230313mzl4w4u92", ["Cache", "CachedData", "CachedExtensionVSIXs"].map { support + "Cursor/" + $0 }),
        ] {
            var c = start(name, L("Thoát ứng dụng trước khi dọn"), "app.badge", .apps)
            if busy([bundle, name], live) { c.category.errors.append(L("Đang mở, hãy thoát trước khi dọn")) }
            for path in paths { c.contents(path, apps: [bundle, name]) }
            try await finish(c)
        }

        return result
    }

    public static func scan(progress: @escaping @Sendable (String) -> Void = { _ in }) async throws -> [CleanCategory] {
        let live = try await running()
        var result = [CleanCategory]()
        func start(_ title: String, _ detail: String, _ icon: String, _ section: CleanSection,
                   auto: Bool = false, warning: String? = nil) -> Collector {
            progress(title)
            return Collector(category: CleanCategory(id: title, title: title, detail: detail, icon: icon,
                                                     section: section, automatic: auto, warning: warning),
                             live: live)
        }
        func finish(_ c: Collector) async throws {
            let category = await c.done()
            try Task.checkCancellation()
            result.append(category)
        }

        // Cleaned by their own category, or holding VM images and offline media.
        let reserved = Set(browsers.map { String($0.1.split(separator: "/")[0]).lowercased() } + [
            "com.microsoft.teams2", "us.zoom.xos", "yarn", "pip", "org.swift.swiftpm", "homebrew",
            "colima", "lima", "com.spotify.client",
        ])

        var c = start(L("Cache người dùng"), L("Bỏ qua ứng dụng đang chạy"), "internaldrive", .system, auto: true)
        if let names = try? fm.contentsOfDirectory(atPath: String(cache.dropLast())) {
            for n in names where !reserved.contains(n.lowercased()) && n != ".DS_Store"
                && !browsers.contains(where: { n.lowercased().hasPrefix($0.2.lowercased()) }) {
                c.add(cache + n, String(cache.dropLast()), apps: [n])
            }
        }
        try await finish(c)

        c = start(L("Nhật ký"), L("Nhật ký và báo cáo chẩn đoán"), "doc.text", .system, auto: true)
        for folder in ["Logs", "DiagnosticReports"] { c.contents(library + folder) }
        try await finish(c)

        result += try await appCaches(library: library, live: live, progress: progress)

        c = start(L("Cache trình quản lý gói"), "npm · Yarn · Bun · pip · SwiftPM · Homebrew", "shippingbox", .developer, auto: true)
        c.add(home + "/.npm/_cacache", home + "/.npm", label: "npm")
        for (n, label) in [("Yarn", "Yarn"), ("pip", "pip"), ("org.swift.swiftpm", "SwiftPM"), ("Homebrew/downloads", "Homebrew")] {
            c.add(cache + n, (cache + n as NSString).deletingLastPathComponent, label: label)
        }
        c.add(home + "/.bun/install/cache", home + "/.bun/install", label: "Bun")
        for n in ["eslint", "prettier", "electron", "node-gyp", "pre-commit", "ruff", "mypy", "vite", "webpack", "prisma"] {
            c.add(home + "/.cache/" + n, home + "/.cache", label: n)
        }
        try await finish(c)

        let xcode = ["com.apple.dt.Xcode", "com.apple.iphonesimulator", "xcodebuild"]
        let developer = library + "Developer/"
        // Busy targets are skipped one by one; say why instead of hiding the whole card.
        func explainBusy(_ c: inout Collector, _ folders: [String], _ apps: [String] = xcode) {
            guard busy(apps, live), folders.contains(where: {
                ((try? fm.contentsOfDirectory(atPath: $0)) ?? []).contains { !$0.hasPrefix(".") }
            }) else { return }
            c.category.errors.append(L("Đang mở, hãy thoát trước khi dọn"))
        }
        c = start("Xcode DerivedData", L("Xcode tự tạo lại khi build"), "hammer", .developer)
        explainBusy(&c, [developer + "Xcode/DerivedData"])
        c.contents(developer + "Xcode/DerivedData", apps: xcode)
        try await finish(c)
        c = start(L("Cache Simulator"), "CoreSimulator/Caches", "iphone", .developer)
        explainBusy(&c, [developer + "CoreSimulator/Caches"])
        c.contents(developer + "CoreSimulator/Caches", apps: xcode)
        try await finish(c)
        c = start("Xcode DeviceSupport", L("Giữ hai phiên bản mới nhất"), "cable.connector", .developer)
        for os in ["iOS", "macOS", "watchOS", "tvOS", "visionOS"] {
            let root = developer + "Xcode/" + os + " DeviceSupport"
            if safe(root, root: developer + "Xcode"), let names = try? versions(root) {
                for n in names.dropFirst(2) { c.add(root + "/" + n, root, apps: xcode, label: os + " " + n, keepNewest: true) }
            }
        }
        try await finish(c)

        progress(L("File sót lại của ứng dụng đã gỡ"))
        result.append(await leftoverCategory(live: live))

        // Large items: never selected automatically, each with its own warning.
        c = start("Xcode Archives", L("Bản build đã lưu trữ để nộp App Store"), "archivebox", .large,
                  warning: L("Không thể tải lại bản build cũ để nộp hoặc symbolicate crash."))
        explainBusy(&c, [developer + "Xcode/Archives"])
        for day in (try? fm.contentsOfDirectory(atPath: developer + "Xcode/Archives")) ?? [] {
            c.add(developer + "Xcode/Archives/" + day, developer + "Xcode/Archives", apps: xcode)
        }
        try await finish(c)
        c = start(L("Thiết bị Simulator"), L("Ứng dụng và dữ liệu trong các simulator"), "ipad.and.iphone", .large,
                  warning: L("Simulator sẽ mất toàn bộ ứng dụng và dữ liệu đã cài."))
        let devices = developer + "CoreSimulator/Devices"
        explainBusy(&c, [devices], xcode + ["simulator", "launchd_sim"])
        for udid in (try? fm.contentsOfDirectory(atPath: devices)) ?? [] where directory(devices + "/" + udid) {
            let plist = NSDictionary(contentsOfFile: devices + "/" + udid + "/device.plist")
            let label = [plist?["name"] as? String, (plist?["runtime"] as? String)?.components(separatedBy: ".").last]
                .compactMap { $0 }.joined(separator: " · ")
            c.add(devices + "/" + udid, devices, apps: xcode + ["simulator", "launchd_sim"],
                  label: label.isEmpty ? udid : label, special: true)
        }
        try await finish(c)
        c = start(L("Bản sao lưu iPhone, iPad"), "MobileSync/Backup", "externaldrive.badge.icloud", .large,
                  warning: L("Bản sao lưu bị xoá không thể khôi phục. Chỉ xoá khi đã có bản sao lưu khác."))
        let backups = support + "MobileSync/Backup"
        if let names = try? fm.contentsOfDirectory(atPath: backups) {
            for b in names where directory(backups + "/" + b) {
                let info = NSDictionary(contentsOfFile: backups + "/" + b + "/Info.plist")
                c.add(backups + "/" + b, backups, label: (info?["Device Name"] as? String) ?? b)
            }
        } else if fm.fileExists(atPath: backups) {
            c.category.needsAccess = true
        }
        try await finish(c)
        c = start(L("Dữ liệu lớn của công cụ"), "Docker · Gradle · Maven · Hugging Face · Ollama", "cube.box", .large,
                  warning: L("Docker mất toàn bộ image và container. Các thư viện và model sẽ phải tải lại."))
        c.add(home + "/Library/Containers/com.docker.docker/Data", home + "/Library/Containers/com.docker.docker",
              apps: ["com.docker.docker", "docker", "com.docker.backend"], label: "Docker Desktop", special: true)
        c.add(home + "/.gradle/caches", home + "/.gradle", apps: ["java"], label: "Gradle")
        c.add(home + "/.m2/repository", home + "/.m2", label: "Maven")
        c.add(home + "/.cache/huggingface", home + "/.cache", label: "Hugging Face")
        c.add(home + "/.ollama/models", home + "/.ollama", apps: ["ollama", "com.electron.ollama"], label: "Ollama")
        try await finish(c)

        progress(L("Snapshot Time Machine"))
        c = start(L("Snapshot Time Machine cục bộ"), L("macOS tự xoá khi thiếu chỗ; xoá ngay cần mật khẩu"), "clock.arrow.circlepath", .large,
                  warning: L("Không thể quay lại các thời điểm này từ snapshot cục bộ."))
        if let info = try? run("/usr/bin/tmutil", ["listlocalsnapshotdates", "/"]), info.status == 0 {
            for date in info.output.split(separator: "\n").map(String.init) where snapshotDate(date) {
                c.category.targets.append(DiskTarget(id: "snapshot:" + date, label: date, size: 0, recent: false,
                                                     kind: .snapshot, root: "/", apps: [], days: 0, stamp: nil,
                                                     project: false, keepNewest: false, special: false))
            }
        }
        try await finish(c)

        c = start(L("Thùng rác"), L("Xoá vĩnh viễn mọi thứ trong Thùng rác"), "trash", .trash)
        if (try? fm.contentsOfDirectory(atPath: home + "/.Trash")) == nil {
            c.category.needsAccess = true
        } else {
            c.contents(home + "/.Trash", special: true)
        }
        try await finish(c)

        c = start(L("Cache và log hệ thống"), L("Cần quản trị viên · Cũ hơn 7 ngày"), "lock.shield", .system)
        func files(_ path: String, _ root: String, _ depth: Int) {
            for n in (try? fm.contentsOfDirectory(atPath: path)) ?? [] {
                let p = path + "/" + n
                guard safe(p, root: root) else { continue }
                if directory(p) {
                    if depth > 1 { files(p, root, depth - 1) }
                } else if n.hasSuffix(".log") || (root == "/Library/Caches" && n.hasSuffix(".cache"))
                            || root.hasSuffix("DiagnosticReports") {
                    c.add(p, root, days: 7, kind: .admin)
                }
            }
        }
        for root in ["/Library/Caches", "/Library/Logs/DiagnosticReports", "/private/var/log"] {
            files(root, root, root.hasSuffix("Caches") ? 5 : 1)
        }
        try await finish(c)
        return merged(result)
    }

    /// Keep the recoverable action and all running-app exclusions, regardless of scan order.
    private static func preferred(_ targets: [DiskTarget]) -> [String: DiskTarget] {
        Dictionary(targets.map { ($0.id, $0) }, uniquingKeysWith: { first, next in
            var winner = next.kind == .trash ? next : first
            winner.apps = Array(Set(first.apps + next.apps))
            if first.stamp != next.stamp { winner.stamp = nil }
            return winner
        })
    }

    static func merged(_ categories: [CleanCategory]) -> [CleanCategory] {
        var remaining = preferred(categories.flatMap(\.targets))
        return categories.map { category in
            var category = category
            category.targets = category.targets.compactMap { t in
                guard remaining[t.id]?.kind == t.kind else { return nil }
                return remaining.removeValue(forKey: t.id)
            }
            return category
        }
    }

    static func snapshotDate(_ s: String) -> Bool {
        s.range(of: #"^\d{4}-\d{2}-\d{2}-\d{6}$"#, options: .regularExpression) != nil
    }

    // MARK: Projects (like `mo purge`)

    /// Build output and dependency folders next to a project marker, under the given roots.
    public static func projects(roots: [String], progress: @escaping @Sendable (String) -> Void = { _ in })
        async throws -> [DiskTarget]
    {
        var c = Collector(category: CleanCategory(id: "projects", title: "", detail: "", icon: "", section: .developer,
                                                  automatic: false), live: [])
        func explore(_ path: String, _ root: String, _ depth: Int) {
            guard depth > 0, !Task.isCancelled, let names = try? fm.contentsOfDirectory(atPath: path) else { return }
            for n in names {
                let p = path + "/" + n
                guard directory(p), safe(p, root: root) else { continue }
                if marked(p) {
                    let project = (path as NSString).lastPathComponent
                    c.add(p, root, label: project + " / " + n, project: true)
                } else if !n.hasPrefix(".") && !["node_modules", "target", "build", "dist", "Pods", "Library"].contains(n) {
                    explore(p, root, depth - 1)
                }
            }
        }
        var done = [String]()
        for root in Set(roots).filter(projectRoot).sorted() where !done.contains(where: { root.hasPrefix($0 + "/") }) {
            done.append(root)
            progress(root)
            explore(root, root, 6)
        }
        try Task.checkCancellation()
        let found = await c.done()
        try Task.checkCancellation()
        return found.targets.sorted { $0.size > $1.size }
    }

    /// A remaining ancestor or nested root may still cover a previously scanned path.
    public static func inProjects(_ targets: [DiskTarget], roots: [String]) -> [DiskTarget] {
        targets.filter { t in t.project && roots.contains { t.id.hasPrefix($0 + "/") } }
    }

    // MARK: Clean

    // Do not pass paths under user-writable parents through the password prompt.
    private static func privilegedFile(_ t: DiskTarget) -> Bool {
        guard t.kind == .admin, safe(t.id, root: t.root), old(t.id, days: 7) else { return false }
        var p = t.id
        var info = stat()
        guard let stamp = t.stamp, stamp.type == S_IFREG, stamp == FileStamp(p) else { return false }
        while p != "/" {
            guard lstat(p, &info) == 0, info.st_uid == 0, info.st_mode & 0o022 == 0, access(p, W_OK) != 0
            else { return false }
            p = (p as NSString).deletingLastPathComponent
        }
        return true
    }

    static func freeSpace() -> Int64? {
        let values = try? URL(fileURLWithPath: home).resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return values?.volumeAvailableCapacity.map { Int64($0) }
    }

    public static func clean(_ selected: [DiskTarget], roots: [String] = []) async -> DiskResult {
        await clean(selected, roots: roots, admin: runAsAdministrator, trash: {
            try fm.trashItem(at: URL(fileURLWithPath: $0), resultingItemURL: nil)
        })
    }

    static func clean(_ selected: [DiskTarget], roots: [String] = [],
                      admin: (String) async throws -> Void, trash: (String) throws -> Void,
                      running: () async throws -> Set<String> = { try await Disk.running(reuseSample: false) },
                      privileged: (DiskTarget) -> Bool = privilegedFile, space: () -> Int64? = freeSpace)
        async -> DiskResult
    {
        var result = DiskResult()
        let before = space()
        var remaining = preferred(selected)
        var cancelled = false
        for target in selected {
            guard let t = remaining.removeValue(forKey: target.id) else { continue }
            let p = t.id
            defer {
                if result.removedIDs.contains(p) { result.removed += 1 }
                else { result.retryIDs.insert(p) }
            }
            do {
                try Task.checkCancellation()
                if cancelled && (t.kind == .snapshot || t.kind == .admin) { throw Cancelled() }
                if t.kind == .snapshot {
                    let date = String(p.dropFirst("snapshot:".count))
                    guard p == "snapshot:" + date, snapshotDate(date) else { throw Failure(L("Không đọc được snapshot Time Machine.")) }
                    try await admin("/usr/bin/tmutil deletelocalsnapshots " + date)
                    result.removedIDs.insert(p)
                    continue
                }
                let changed = Failure(L("Tệp đã thay đổi hoặc vẫn đang được sử dụng. Chưa xoá."))
                guard let file = t.stamp, safe(p, root: t.root), file == FileStamp(p) else { throw changed }
                if t.project {
                    guard roots.contains(where: { p.hasPrefix($0 + "/") && projectRoot($0) }) else {
                        throw Failure(L("Ngoài thư mục dự án đã chọn."))
                    }
                }
                if t.kind == .delete {
                    // Check the whole tree for sockets and other volumes before removing anything.
                    _ = try walk(p, root: t.root, device: file.device, inode: file.inode, special: t.special)
                }
                if t.leftoverID != nil {
                    guard await stillLeftover(t) else { throw changed }
                }
                if !t.apps.isEmpty {
                    let live = try await running()
                    guard !busy(t.apps, live) else { throw Failure(L("Đang mở, hãy thoát trước khi dọn")) }
                }
                try Task.checkCancellation()
                guard safe(p, root: t.root), file == FileStamp(p), old(p, days: t.days),
                      !t.project || marked(p),
                      try !t.keepNewest || versions(t.root).dropFirst(2).contains((p as NSString).lastPathComponent)
                else { throw changed }
                switch t.kind {
                case .trash:
                    try trash(p)
                    result.trashBytes += t.size
                case .admin:
                    guard privileged(t) else { throw Failure(L("Không xác minh được tệp.")) }
                    // Recheck after the password dialog too. Do not silently count a missing file.
                    let expected = "\(file.device):\(file.inode):\(file.modified):\(file.changed):\(file.size)"
                    let path = shellQuote(p)
                    try await admin("[ ! -L \(path) ] && [ \"$(/usr/bin/stat -f '%d:%i:%m:%c:%z' \(path))\" = '\(expected)' ] && /bin/rm -- \(path)")
                    result.removedBytes += t.size
                case .delete:
                    result.removedBytes += try walk(p, root: t.root, device: file.device, deleting: true,
                                                    inode: file.inode, special: t.special)
                case .snapshot: break
                }
                result.removedIDs.insert(p)
            } catch let partial as Partial {
                result.removedBytes += partial.freed
                result.errors.append(partial.localizedDescription)
            } catch is Cancelled {
                cancelled = true
                result.errors.append(p + " · " + L("Đã huỷ"))
            } catch {
                result.errors.append(p + " · " + error.localizedDescription)
            }
        }
        // APFS may reclaim blocks later. This signed observation is separate from file sizes.
        result.recordChange(from: before, to: space())
        return result
    }
}

/// Single-quotes a value for /bin/sh.
func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

/// Suspend excess readers without blocking cooperative executor threads.
/// The operation runs outside the actor so independent walks can overlap.
actor DiskReads {
    static let limit = 4
    static let shared = DiskReads()
    private var available = limit
    private var waiting = [CheckedContinuation<Void, Never>]()

    func run<T: Sendable>(_ operation: @Sendable () async -> T) async -> T? {
        guard !Task.isCancelled else { return nil }
        if available > 0 { available -= 1 }
        else { await withCheckedContinuation { waiting.append($0) } }
        defer {
            if waiting.isEmpty { available += 1 }
            else { waiting.removeFirst().resume() }
        }
        guard !Task.isCancelled else { return nil }
        let value = await operation()
        return Task.isCancelled ? nil : value
    }
}

extension Disk {
    package static func measureChildren(of root: String) async -> Int {
        var collector = Collector(category: CleanCategory(id: "bench", title: "", detail: "", icon: "",
                                                         section: .developer, automatic: false), live: [])
        // Project candidates retain even tiny fixtures below the cache size cutoff.
        for name in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
            collector.add(root + "/" + name, root, project: true)
        }
        let result = await collector.done()
        return result.targets.count
    }
}
