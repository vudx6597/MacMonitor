import Foundation
import Testing

@testable import MonitorCore

@Test func tuneKeepsEachAdminResult() async {
    let tasks = Tune.all.filter { ["dns", "purge"].contains($0.id) }
    var calls = [String]()
    let report = await Tune.run(tasks, space: { 100 }) { command in
        calls.append(command)
        if command == tasks[0].command { throw Failure("DNS failed") }
    }
    #expect(calls == tasks.map(\.command))
    #expect(report.results == ["dns": .failed("DNS failed"), "purge": .success])
}

@Test(arguments: [0, 1]) func tuneCancellationStopsRemainingPrompts(completed: Int) async {
    let tasks = Tune.all.filter(\.admin)
    var prompts = 0
    let report = await Tune.run(tasks, space: { 100 }) { _ in
        prompts += 1
        if prompts > completed { throw Cancelled() }
    }
    #expect(prompts == completed + 1)
    #expect(report.results.count == tasks.count)
    #expect(tasks.prefix(completed).allSatisfy { report.results[$0.id] == .success })
    #expect(tasks.dropFirst(completed).allSatisfy { report.results[$0.id] == .cancelled })
    #expect(report.disk.removed == 0)
}

@Test func tuneCountsOnlyCompletedFileActions() async throws {
    let fm = FileManager.default
    let base = "/private/tmp/" + UUID().uuidString
    let folder = base + "/Saved Application State/org.test.closed.savedState"
    let prefs = base + "/Preferences"
    try fm.createDirectory(atPath: base, withIntermediateDirectories: false)
    defer { try? fm.removeItem(atPath: base) }
    try fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try Data(count: 4096).write(to: URL(fileURLWithPath: folder + "/old"))
    try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -31 * 86400)], ofItemAtPath: folder)
    try fm.createDirectory(atPath: prefs, withIntermediateDirectories: false)
    let broken = prefs + "/org.test.broken.plist", changed = prefs + "/org.test.changed.plist"
    for path in [broken, changed, prefs + "/org.test.running.plist", prefs + "/com.apple.finder.plist"] {
        try Data("invalid plist <<<".utf8).write(to: URL(fileURLWithPath: path))
    }
    try fm.createSymbolicLink(atPath: prefs + "/link.plist", withDestinationPath: broken)
    let deleted = Disk.measure(folder), trashed = Disk.measure(broken)
    let tasks = Tune.all.filter { ["state", "plist"].contains($0.id) }
    var space: [Int64] = [500, 400], moved = [String]()
    let report = await Tune.run(tasks, library: base + "/", clean: { targets in
        if targets.contains(where: { $0.id == changed }) {
            do { try Data("new content".utf8).write(to: URL(fileURLWithPath: changed), options: .atomic) }
            catch { Issue.record(error) }
        }
        return await Disk.clean(targets, admin: { _ in Issue.record("Unexpected admin") },
                                trash: { moved.append($0) }, running: { ["org.test.running"] }, space: { 100 })
    }, space: { space.removeFirst() }) { _ in Issue.record("Unexpected admin") }
    #expect(moved == [broken])
    #expect(!fm.fileExists(atPath: folder))
    #expect(report.results["state"] == .success)
    #expect(report.results["plist"]?.error?.contains("org.test.changed") == true)
    #expect(report.results["plist"]?.error?.contains("org.test.running") == true)
    #expect(report.disk.removed == 2)
    #expect(report.disk.removedBytes == deleted)
    #expect(report.disk.trashBytes == trashed)
    #expect(report.disk.freeSpaceChange == -100)
}

@Test func diskExplorerRejectsAReplacedEntry() async throws {
    let fm = FileManager.default
    let base = "/private/tmp/" + UUID().uuidString
    try fm.createDirectory(atPath: base, withIntermediateDirectories: false)
    defer { try? fm.removeItem(atPath: base) }
    let url = URL(fileURLWithPath: base + "/item")
    try Data([1]).write(to: url)
    let nodes = await DiskNode.children(of: base)
    let node = try #require(nodes.first)
    #expect(node.unchangedAndUnused([]))
    let process = Item(pid: 12345, parent: 1, uid: getuid(), cpu: 0, ram: 0, age: "", path: node.path, start: 1)
    #expect(!node.unchangedAndUnused([process]))
    try Data([2]).write(to: url, options: .atomic)
    #expect(!node.unchangedAndUnused([]))
}
