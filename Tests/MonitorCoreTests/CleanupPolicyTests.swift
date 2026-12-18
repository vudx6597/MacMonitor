import Foundation
import Testing

@testable import MonitorCore

private let fm = FileManager.default

private func fixture(_ path: String) throws {
    try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try Data(count: 64 * 1024).write(to: URL(fileURLWithPath: path))
    try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -31 * 86400)], ofItemAtPath: path)
}

private func category(_ section: CleanSection = .system) -> CleanCategory {
    CleanCategory(id: "test", title: "", detail: "", icon: "", section: section, automatic: true)
}

@Test func oldCacheIsOnlyTrashedOnce() async throws {
    let base = "/private/tmp/" + UUID().uuidString
    defer { try? fm.removeItem(atPath: base) }
    let library = base + "/Library/", root = library + "Caches", id = "com.mmtestvendor.ghost"
    let path = root + "/" + id
    try fixture(path)
    var collector = Disk.Collector(category: category(), live: [])
    collector.add(path, root, apps: ["Ghost"])
    let cache = await collector.done()
    let leftovers = await Disk.leftoverCategory(live: [], library: library, installed: [])
    #expect(cache.automaticIDs == [path])
    #expect(leftovers.targets.first?.apps == [id])
    for input in [[cache, leftovers], [leftovers, cache]] {
        let merged = Disk.merged(input)
        #expect(merged.flatMap(\.targets).map(\.id) == [path])
        #expect(merged.first { !$0.targets.isEmpty }?.section == .leftovers)
        #expect(merged.reduce(0) { $0 + $1.size } == 64 * 1024)
        #expect(merged.flatMap(\.automaticIDs).isEmpty)
        let targets = input.flatMap(\.targets)
        var trashed = [String]()
        var capacity: [Int64] = [100, 90]
        let r = await Disk.clean(targets, admin: { _ in Issue.record("unexpected admin") },
                                 trash: { trashed.append($0) }, running: { [] }, space: { capacity.removeFirst() })
        #expect(trashed == [path])
        #expect(r.removedIDs == [path])
        let updated = await r.updating(merged.flatMap(\.targets))
        #expect(updated.isEmpty)
        #expect(fm.fileExists(atPath: path))
        #expect(r.errors.isEmpty && r.removed == 1)
        #expect(r.trashBytes == 64 * 1024 && r.removedBytes == 0 && r.freeSpaceChange == -10)
        for app in [id, "ghost"] {
            let open = await Disk.clean(merged.flatMap(\.targets), admin: { _ in },
                                        trash: { _ in Issue.record("app open") }, running: { [app] })
            #expect(open.retryIDs == [path])
            #expect(open.removed == 0 && open.errors.count == 1)
        }
    }
}

@Test func projectScopeAfterRemovingRoots() async throws {
    let base = "/private/tmp/" + UUID().uuidString
    defer { try? fm.removeItem(atPath: base) }
    let a = base + "/A", b = base + "/AB", nested = a + "/sub"
    var collector = Disk.Collector(category: category(), live: [])
    for dir in [a, nested, b] {
        try fixture(dir + "/package.json")
        try fixture(dir + "/node_modules/data")
        collector.add(dir + "/node_modules", base, project: true)
    }
    let targets = await collector.done().targets
    #expect(targets.count == 3)
    let remaining = Disk.inProjects(targets, roots: [b])
    #expect(remaining.map(\.id) == [b + "/node_modules"])
    #expect(Disk.inProjects(targets, roots: [nested]).map(\.id) == [nested + "/node_modules"])
    #expect(Disk.inProjects(targets, roots: [a, nested]).count == 2)
    #expect(Disk.inProjects(targets, roots: [a]).count == 2)
    #expect(Disk.inProjects(targets, roots: []).isEmpty)
    let stale = await Disk.clean(remaining, roots: [a], admin: { _ in }, trash: { _ in })
    #expect(stale.removed == 0 && stale.errors.count == 1)
    #expect(fm.fileExists(atPath: b + "/node_modules/data"))
}

@Test func largeItemsAndPersonalDataRequireOptIn() async throws {
    let base = "/private/tmp/" + UUID().uuidString
    defer { try? fm.removeItem(atPath: base) }
    var collector = Disk.Collector(category: category(.large), live: [])
    for name in ["Backup", "Archives", "Devices", "Docker", "models", "Gradle"] {
        try fixture(base + "/" + name)
        collector.add(base + "/" + name, base)
    }
    let large = await collector.done()
    #expect(large.targets.count == 6)
    #expect(large.automaticIDs.isEmpty)
    let identity = try #require(FileStamp(base + "/Backup"))
    let data = ["Application Support", "Containers", "Group Containers", "Caches"].map {
        Leftover(path: Disk.library + $0 + "/com.example.demo", size: 1, identity: identity)
    }
    #expect(data.filter(\.automatic).map(\.kind) == ["Caches"])
    var snapshots = category()
    snapshots.targets = [DiskTarget(id: "snapshot:2026-12-18-000000", label: "", size: 0, recent: false,
                                    kind: .snapshot, root: "/", apps: [], days: 0, stamp: nil,
                                    project: false, keepNewest: false, special: false)]
    #expect(snapshots.automaticIDs.isEmpty)
    var commands = [String]()
    let manual = await Disk.clean(snapshots.targets, admin: { commands.append($0) }, trash: { _ in })
    #expect(commands.count == 1 && manual.removed == 1)
    #expect(manual.removedBytes == 0 && manual.trashBytes == 0)
}

@Test func appOnlyPreservesDataAndRejectsReplacements() throws {
    let base = "/private/tmp/" + UUID().uuidString
    defer { try? fm.removeItem(atPath: base) }
    let path = base + "/Demo.app", data = base + "/Library/Application Support/Demo"
    try fixture(path + "/Contents/Info.plist")
    try fixture(data)
    let app = InstalledApp(path: path, name: "Demo", bundleID: "com.example.demo", version: "",
                           apple: false, identity: try #require(FileStamp(path)))
    let personal = Leftover(path: data, size: Disk.measure(data), identity: try #require(FileStamp(data)))
    #expect(Apps.uninstallURLs(app, leftovers: []).map(\.path) == [path])
    #expect(fm.fileExists(atPath: personal.path))
    try Data([1]).write(to: URL(fileURLWithPath: data))
    #expect(!personal.identity.matches(data))
    try fm.moveItem(atPath: path, toPath: base + "/Original.app")
    try fixture(path + "/Contents/Info.plist")
    #expect(!app.identity.matches(path))
}

@Test func recheckBeforeEachRemoval() async throws {
    let base = "/private/tmp/" + UUID().uuidString
    defer { try? fm.removeItem(atPath: base) }
    var collector = Disk.Collector(category: category(), live: [])
    for name in ["first", "second"] {
        try fixture(base + "/" + name)
        collector.add(base + "/" + name, base, apps: ["Editor"])
    }
    let targets = await collector.done().targets
    var calls = 0
    let result = await Disk.clean(targets, admin: { _ in }, trash: { _ in }, running: {
        calls += 1
        return calls == 1 ? [] : ["editor"]
    }, space: { nil })
    #expect(result.removed == 1 && result.removedBytes == 65536 && result.trashBytes == 0)
    #expect(result.errors.count == 1 && result.freeSpaceChange == nil)
    #expect(!fm.fileExists(atPath: base + "/first"))
    #expect(fm.fileExists(atPath: base + "/second"))
}

@Test func adminCountsOnlyCompletedFiles() async throws {
    let base = "/private/tmp/" + UUID().uuidString
    defer { try? fm.removeItem(atPath: base) }
    let path = base + "/test.log"
    try fixture(path)
    var collector = Disk.Collector(category: category(), live: [])
    collector.add(path, base, days: 7, kind: .admin)
    let targets = await collector.done().targets
    var attempts = 0
    let cancelled = await Disk.clean(targets, admin: { _ in attempts += 1; throw Cancelled() },
                                     trash: { _ in }, privileged: { _ in true }, space: { 10 })
    #expect(attempts == 1)
    #expect(cancelled.removed == 0 && cancelled.removedBytes == 0 && cancelled.errors.count == 1)
    var capacity: [Int64] = [12, 30]
    let success = await Disk.clean(targets, admin: { command in
        #expect(command.contains(shellQuote(path)))
        attempts += 1
    }, trash: { _ in }, privileged: { _ in true }, space: { capacity.removeFirst() })
    #expect(attempts == 2)
    #expect(success.errors.isEmpty && success.removed == 1)
    #expect(success.removedBytes == 64 * 1024 && success.trashBytes == 0 && success.freeSpaceChange == 18)
}

@Test func changedOrReopenedCacheIsSkipped() async throws {
    let base = "/private/tmp/" + UUID().uuidString
    defer { try? fm.removeItem(atPath: base) }
    let path = base + "/cache"
    try fixture(path)
    var collector = Disk.Collector(category: category(), live: [])
    collector.add(path, base, apps: ["Slack"])
    let targets = await collector.done().targets
    let reopened = await Disk.clean(targets, admin: { _ in }, trash: { _ in }, running: { ["slack"] })
    #expect(reopened.removed == 0 && reopened.errors.count == 1)
    try Data([1]).write(to: URL(fileURLWithPath: path))
    for change in 0..<3 {
        if change == 1 {
            try fm.moveItem(atPath: path, toPath: base + "/original")
            try fixture(path)
        } else if change == 2 {
            try fm.moveItem(atPath: path, toPath: base + "/replacement")
            try fm.createSymbolicLink(atPath: path, withDestinationPath: base + "/replacement")
        }
        let r = await Disk.clean(targets, admin: { _ in }, trash: { _ in }, running: { [] })
        #expect(r.removed == 0 && r.removedBytes == 0)
        #expect(r.errors.first?.contains(L("Tệp đã thay đổi hoặc vẫn đang được sử dụng. Chưa xoá.")) == true)
        #expect(fm.fileExists(atPath: path))
    }
}

@Test func refreshOnlyFailedTargets() async throws {
    let root = "/private/tmp/" + UUID().uuidString
    defer { try? fm.removeItem(atPath: root) }
    let failed = root + "/changed", untouched = root + "/other"
    try fixture(failed)
    try fixture(untouched)
    var collector = Disk.Collector(category: category(), live: [])
    collector.add(failed, root)
    collector.add(untouched, root)
    let targets = await collector.done().targets
    for path in [failed, untouched] {
        try Data(count: 32768).write(to: URL(fileURLWithPath: path), options: [])
    }
    let result = await Disk.clean(targets.filter { $0.id == failed }, admin: { _ in }, trash: { _ in })
    #expect(result.retryIDs == [failed])
    let updated = await result.updating(targets)
    #expect(updated.first { $0.id == failed }?.size == 32768)
    #expect(updated.first { $0.id == untouched }?.size == 65536)
}

@Test func cancelledReadsDiscardLateValues() async {
    let result = await Task {
        await DiskReads.shared.run {
            withUnsafeCurrentTask { $0?.cancel() }
            return 42
        }
    }.value
    #expect(result == nil)
}
