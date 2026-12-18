import AppKit

/// An app bundle in /Applications or ~/Applications.
public struct InstalledApp: Identifiable, Hashable, Sendable {
    public let path: String, name: String, bundleID: String, version: String
    public var size: Int64 = 0
    public var lastUsed: Date?
    /// Installed by macOS itself or signed by Apple and kept in /System: not offered for removal.
    public let apple: Bool
    let identity: FileStamp
    public var id: String { path }
}

/// A file or folder that belongs to an app (preferences, caches, containers…).
public struct Leftover: Identifiable, Hashable, Sendable {
    public let path: String, size: Int64
    let identity: FileStamp
    public var id: String { path }
    public var automatic: Bool { !["Application Support", "Containers", "Group Containers"].contains(kind) }
    public var kind: String {
        let parts = path.dropFirst(Disk.library.count).split(separator: "/")
        return parts.first.map(String.init) ?? ""
    }
}

public enum Apps {
    static let folders = ["/Applications", home + "/Applications"]

    private static func bundles(in folder: String, depth: Int = 2) -> [String] {
        guard !Task.isCancelled, depth > 0, let names = try? Disk.fm.contentsOfDirectory(atPath: folder) else { return [] }
        return names.flatMap { n -> [String] in
            guard !Task.isCancelled else { return [] }
            let p = folder + "/" + n
            if n.hasSuffix(".app") { return [p] }
            return Disk.directory(p) && !n.hasPrefix(".") ? bundles(in: p, depth: depth - 1) : []
        }
    }

    /// Bundle ids of every installed app, macOS's own included, for spotting leftovers.
    static func installedIDs() -> Set<String> {
        var ids = Set<String>()
        for folder in folders + ["/System/Applications", "/System/Applications/Utilities", "/Library/Application Support"] {
            for b in bundles(in: folder, depth: folder.hasPrefix("/Library") ? 3 : 2) {
                if let id = Bundle(path: b)?.bundleIdentifier?.lowercased() { ids.insert(id) }
            }
        }
        return ids
    }

    public static func installed() async -> [InstalledApp] {
        guard !Task.isCancelled else { return [] }
        let paths = folders.flatMap { bundles(in: $0) }
        return await withTaskGroup(of: InstalledApp?.self) { group in
            var pending = paths[...]
            func next() {
                guard !Task.isCancelled, let p = pending.popFirst() else { return }
                group.addTask(priority: .utility) {
                    await DiskReads.shared.run {
                        guard let identity = FileStamp(p), identity.type == S_IFDIR, Disk.physical(p),
                              let b = Bundle(path: p), let id = b.bundleIdentifier else { return nil }
                        let info = b.infoDictionary ?? [:]
                        let name = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String)
                            ?? ((p as NSString).lastPathComponent as NSString).deletingPathExtension
                        var app = InstalledApp(path: p, name: name, bundleID: id,
                                               version: (info["CFBundleShortVersionString"] as? String) ?? "",
                                               apple: id.hasPrefix("com.apple.") && !p.hasPrefix(home), identity: identity)
                        app.size = Disk.measure(p)
                        guard !Task.isCancelled else { return nil }
                        app.lastUsed = (try? URL(fileURLWithPath: p).resourceValues(forKeys: [.contentAccessDateKey]))?.contentAccessDate
                        if let item = MDItemCreate(nil, p as CFString),
                           let used = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date { app.lastUsed = used }
                        return app
                    } ?? nil
                }
            }
            for _ in 0..<DiskReads.limit { next() }
            var apps = [InstalledApp]()
            for await app in group {
                guard !Task.isCancelled else { return [] }
                if let app { apps.append(app) }
                next()
            }
            return apps.sorted { $0.size > $1.size }
        }
    }

    /// Where apps keep their data, by bundle id (`B`) or exact app name (`N`).
    static func candidates(bundleID b: String, name n: String) -> [String] {
        let l = Disk.library
        var list = [
            "Application Support/\(b)", "Caches/\(b)", "Preferences/\(b).plist", "Saved Application State/\(b).savedState",
            "Containers/\(b)", "HTTPStorages/\(b)", "HTTPStorages/\(b).binarycookies", "WebKit/\(b)", "Logs/\(b)",
            "Cookies/\(b).binarycookies", "Application Scripts/\(b)", "LaunchAgents/\(b).plist",
        ].map { l + $0 }
        // Names are only trusted when long enough not to clash with other software.
        if n.count >= 4, !n.contains("/") {
            list += ["Application Support/\(n)", "Caches/\(n)", "Logs/\(n)"].map { l + $0 }
        }
        let lower = b.lowercased()
        for folder in ["Group Containers", "Preferences/ByHost", "LaunchAgents"] {
            for entry in (try? Disk.fm.contentsOfDirectory(atPath: l + folder)) ?? [] {
                let e = entry.lowercased()
                if folder == "Group Containers" ? (e.hasSuffix("." + lower) || e == "group." + lower)
                    : e.hasPrefix(lower + ".") { list.append(l + folder + "/" + entry) }
            }
        }
        return list
    }

    /// Data an app left in ~/Library. Each path must pass the cleanup safety check.
    public static func leftovers(of app: InstalledApp) -> [Leftover] {
        var seen = Set<String>()
        return candidates(bundleID: app.bundleID, name: app.name).compactMap { p in
            guard seen.insert(p).inserted, let identity = FileStamp(p),
                  safeLeftover(p) else { return nil }
            return Leftover(path: p, size: Disk.measure(p), identity: identity)
        }.sorted { $0.size > $1.size }
    }

    /// Inside ~/Library, never a top-level folder, never a protected name.
    static func safeLeftover(_ p: String) -> Bool {
        let rest = p.dropFirst(Disk.library.count).split(separator: "/")
        guard p.hasPrefix(Disk.library), rest.count >= 2 else { return false }
        let root = Disk.library + rest.dropLast().joined(separator: "/")
        // Containers are blocked for cleanup in general but are exactly what an uninstall removes.
        if rest.first == "Containers" || rest.first == "Group Containers" {
            return rest.count == 2 && !rest[1].lowercased().hasPrefix("com.apple.") && Disk.physical(p)
        }
        return Disk.safe(p, root: root)
    }

    private static func verified(_ app: InstalledApp) -> Bool {
        let info = app.path + "/Contents/Info.plist"
        return !app.apple && app.path != Bundle.main.bundlePath && app.path.hasSuffix(".app")
            && folders.contains { app.path.hasPrefix($0 + "/") }
            && Disk.physical(info) && app.identity.matches(app.path)
            && NSDictionary(contentsOfFile: info)?["CFBundleIdentifier"] as? String == app.bundleID
    }

    static func uninstallURLs(_ app: InstalledApp, leftovers: [Leftover]) -> [URL] {
        [URL(fileURLWithPath: app.path)] + leftovers.map { URL(fileURLWithPath: $0.path) }
    }

    /// Quits the app if it runs, then moves it and the chosen leftovers to the Trash.
    /// Uses Finder (NSWorkspace.recycle), which asks for a password when the app needs one.
    @MainActor public static func uninstall(_ app: InstalledApp, leftovers: [Leftover]) async -> [String] {
        var errors = [String]()
        guard verified(app) else { return [L("Không xác minh được ứng dụng.")] }
        for r in NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID) {
            if r.bundleURL?.path == app.path { r.terminate() }
        }
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline, !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty {
            try? await Task.sleep(for: .milliseconds(200))
        }
        let rows: [Item]
        do { rows = try await Task.detached { try snapshot() }.value }
        catch { return [error.localizedDescription] }
        guard NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty,
              !rows.contains(where: { $0.path.hasPrefix(app.path + "/") }) else {
            return [String(format: L("%@ vẫn đang chạy."), app.name)]
        }
        guard verified(app) else { return [L("Không xác minh được ứng dụng.")] }
        let selected = leftovers.filter { item in
            guard safeLeftover(item.path), item.identity.matches(item.path) else {
                errors.append(item.path + " · " + L("Tệp đã thay đổi hoặc vẫn đang được sử dụng. Chưa xoá."))
                return false
            }
            return true
        }
        let urls = uninstallURLs(app, leftovers: selected)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            NSWorkspace.shared.recycle(urls) { _, error in
                if let error { errors.append(error.localizedDescription) }
                done.resume()
            }
        }
        return errors
    }
}

extension Disk {
    static func physical(_ path: String) -> Bool {
        guard path.hasPrefix("/"), !path.contains("//"), path.rangeOfCharacter(from: .controlCharacters) == nil else { return false }
        var current = ""
        for part in path.split(separator: "/") {
            guard part != ".", part != ".." else { return false }
            current += "/" + part
            var info = stat()
            guard lstat(current, &info) == 0, info.st_mode & S_IFMT != S_IFLNK else { return false }
        }
        return true
    }

    /// Reverse-DNS names (com.vendor.app) in ~/Library whose app is no longer installed,
    /// untouched for 30 days. Kept when any installed app comes from the same vendor,
    /// since vendors share helpers and settings between their apps.
    static func leftoverCategory(live: Set<String>, library: String = Disk.library,
                                 installed: Set<String> = Apps.installedIDs()) async -> CleanCategory {
        var c = Collector(category: CleanCategory(
            id: "leftovers", title: L("File sót lại của ứng dụng đã gỡ"),
            detail: L("Cài đặt, cache và dữ liệu của ứng dụng không còn trên máy · chuyển vào Thùng rác"),
            icon: "shippingbox.and.arrow.backward", section: .leftovers, automatic: false,
            warning: L("Các mục được chuyển vào Thùng rác, có thể khôi phục nếu cần.")), live: live)
        let vendors = Set(installed.map { $0.split(separator: ".").prefix(2).joined(separator: ".") })
        let pattern = #"^[a-z0-9-]+\.[a-z0-9-]+\.[a-z0-9.-]+$"#
        for folder in ["Application Support", "Caches", "Preferences", "Saved Application State", "HTTPStorages",
                       "WebKit", "Logs", "LaunchAgents"] {
            let root = library + folder
            for entry in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
                var id = entry.lowercased()
                for suffix in [".plist", ".savedstate", ".binarycookies"] where id.hasSuffix(suffix) {
                    id = String(id.dropLast(suffix.count))
                }
                guard id.range(of: pattern, options: .regularExpression) != nil,
                      !installed.contains(where: { id == $0 || id.hasPrefix($0 + ".") }),
                      !vendors.contains(id.split(separator: ".").prefix(2).joined(separator: ".")),
                      !busy([id], live), await !sharedID(id) else { continue }
                // A launch agent is only left over when the program it starts is gone.
                if folder == "LaunchAgents", let program = launchProgram(root + "/" + entry), fm.fileExists(atPath: program) { continue }
                c.add(root + "/" + entry, root, apps: [id], days: 30, kind: .trash, label: folder + " · " + entry)
            }
        }
        return await c.done()
    }

    /// Names that belong to macOS, to command line tools (no app bundle to look for) or to
    /// frameworks shared by many apps: never treated as leftovers.
    @MainActor static func sharedID(_ id: String) -> Bool {
        let parts = id.split(separator: ".")
        if parts.contains("apple") { return true }
        let prefixes = ["org.cups.", "org.python.", "net.java.", "com.oracle.", "org.sparkle-project.", "com.firebase.",
                        "com.android.", "com.google.keystone", "com.google.googleupdater", "com.microsoft.autoupdate",
                        "org.mozilla.updater", "com.github.", "org.nodejs.", "org.swift.", "com.docker.", "io.homebrew.",
                        "org.videolan.vlc.updater", "com.jetbrains.toolbox"]
        if prefixes.contains(where: id.hasPrefix) { return true }
        // Registered with Launch Services somewhere else (inside another bundle, an SDK, a disk image).
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil
    }

    static func stillLeftover(_ t: DiskTarget) async -> Bool {
        if t.root.hasSuffix("/LaunchAgents"), let program = launchProgram(t.id), fm.fileExists(atPath: program) {
            return false
        }
        guard let id = t.leftoverID else { return false }
        return await !sharedID(id)
    }

    static func launchProgram(_ plist: String) -> String? {
        guard let d = NSDictionary(contentsOfFile: plist) else { return nil }
        return (d["Program"] as? String) ?? (d["ProgramArguments"] as? [String])?.first
    }
}
