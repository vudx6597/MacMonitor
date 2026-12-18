import Foundation
import Testing

@testable import MonitorCore

private func process(_ path: String, _ ram: Double) -> Item {
    Item(pid: 999999, parent: 1, uid: getuid(), cpu: 0, ram: ram, age: "", path: path, start: 1)
}

@Test func nestedHelpers() {
    let apps = ["/A.app", "/A.app/B.app"].enumerated().map {
        OpenApp(
            pid: Int32($0.offset), name: "App", bundle: $0.element, windows: 0, hidden: false,
            active: false)
    }
    let rows = [
        process("/A.app/main", 80), process("/A.app/H.app/helper", 50),
        process("/A.app/B.app/renderer", 250), process("/opt/node", 150),
        process("/opt/python", 149),
        process("/System/test", 300),
    ]
    let result = measure(apps, rows)
    #expect(result.map(\.ram) == [250, 130])
    #expect(result.map(\.processes) == [1, 2])
    #expect(looseProcesses(rows).map(\.name) == ["node"])
}

@Test func freeMemoryAndTranslations() {
    var s = SystemSample()
    s.memoryTotal = 100
    s.memoryApp = 20
    s.memoryWired = 15
    s.memoryCompressed = 10
    s.memoryCached = 40
    #expect(s.memoryFree == 15)
    s.memoryCached = 80
    #expect(s.memoryFree == 0)
    #expect(Language.strings["Dọn dẹp"]?.count == 4)
    #expect(Language.strings.values.allSatisfy { $0.count == 4 })
}

@Test func diskSafety() throws {
    let fm = FileManager.default
    let base = "/private/tmp/" + UUID().uuidString
    defer { try? fm.removeItem(atPath: base) }
    let root = base + "/cache"
    try fm.createDirectory(atPath: root, withIntermediateDirectories: true)
    let outside = base + "/outside"
    let file = root + "/file"
    for p in [
        outside, file, root + "/com.spotify.client", root + "/com.apple.finder.foo", root + "/.ssh",
    ] {
        try Data([1]).write(to: URL(fileURLWithPath: p))
    }
    try fm.createSymbolicLink(atPath: root + "/link", withDestinationPath: base)
    for p in [
        outside, root + "/link", root + "/link/outside", root + "/../outside",
        root + "/com.spotify.client", root + "/com.apple.finder.foo", root + "/.ssh", "",
        "relative",
        root + "/file\n",
    ] {
        #expect(!Disk.safe(p, root: root))
    }
    #expect(Disk.safe(file, root: root))
    #expect(!Disk.old(file, days: 7))
    try fm.setAttributes(
        [.modificationDate: Date(timeIntervalSinceNow: -8 * 86400)], ofItemAtPath: file)
    #expect(Disk.old(file, days: 7))
    var s = stat()
    _ = lstat(file, &s)
    #expect(throws: Error.self) {
        try Disk.walk(root + "/link/outside", root: root, device: s.st_dev, deleting: true)
    }
    _ = try Disk.walk(file, root: root, device: s.st_dev, deleting: true)
    #expect(!fm.fileExists(atPath: file))
    #expect(fm.fileExists(atPath: outside))
}

@Test func browserAndAppCaches() async throws {
    let fm = FileManager.default
    let base = "/private/tmp/" + UUID().uuidString
    try fm.createDirectory(atPath: base, withIntermediateDirectories: false)
    defer { try? fm.removeItem(atPath: base) }
    let library = base + "/Library/"
    let chrome = library + "Caches/Google/Chrome"
    let slack = library + "Application Support/Slack/Cache"
    let discord = library + "Application Support/discord/Cache"
    for folder in [chrome, slack, discord] {
        try fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try Data([1]).write(to: URL(fileURLWithPath: folder + "/tiny"))
    }
    for folder in [chrome, slack] {
        try Data(count: 64 * 1024).write(to: URL(fileURLWithPath: folder + "/data"))
    }

    let closed = try await Disk.appCaches(library: library, live: [])
    #expect(closed.map(\.id) == ["Chrome", "Slack"])
    #expect(closed.flatMap(\.targets).map(\.id) == [chrome + "/data", slack + "/data"])
    #expect(closed.allSatisfy { $0.errors.isEmpty && $0.targets.count == 1 })

    let live: Set<String> = ["com.google.chrome", "slack"]
    let open = try await Disk.appCaches(library: library, live: live)
    #expect(open.map(\.id) == ["Chrome", "Slack"])
    #expect(open.allSatisfy { $0.targets.isEmpty && !$0.errors.isEmpty })
    #expect(closed.flatMap(\.targets).allSatisfy { Disk.busy($0.apps, live) })
}

@Test func projectMarkers() throws {
    let fm = FileManager.default
    let base = "/private/tmp/" + UUID().uuidString
    try fm.createDirectory(atPath: base, withIntermediateDirectories: true)
    defer { try? fm.removeItem(atPath: base) }
    for (name, marker) in [
        ("target", "Cargo.toml"), ("node_modules", "package.json"),
        ("build", "build.gradle.kts"), (".venv", "pyproject.toml"),
        (".build", "Package.swift"), ("Pods", "Podfile"), (".dart_tool", "pubspec.yaml"),
    ] {
        let candidate = base + "/" + name
        #expect(!Disk.marked(candidate))
        try Data().write(to: URL(fileURLWithPath: base + "/" + marker))
        #expect(Disk.marked(candidate))
    }
    #expect(!Disk.marked(base + "/src"))
}

@Test func targetWithLinksInside() throws {
    let fm = FileManager.default
    let base = "/private/tmp/" + UUID().uuidString
    defer { try? fm.removeItem(atPath: base) }
    let project = base + "/app", modules = project + "/node_modules"
    let keep = base + "/keep.txt"
    try fm.createDirectory(atPath: modules + "/history/lib", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: modules + "/.bin", withIntermediateDirectories: true)
    try Data([1, 2, 3]).write(to: URL(fileURLWithPath: modules + "/history/lib/index.js"))
    try Data([7]).write(to: URL(fileURLWithPath: keep))
    // .bin links point inside, and one points outside the target: only the links go.
    try fm.createSymbolicLink(atPath: modules + "/.bin/history", withDestinationPath: "../history/lib/index.js")
    try fm.createSymbolicLink(atPath: modules + "/.bin/outside", withDestinationPath: keep)
    try fm.createSymbolicLink(atPath: modules + "/folder-link", withDestinationPath: base)
    var s = stat()
    _ = lstat(modules, &s)
    #expect(try Disk.walk(modules, root: project, device: s.st_dev) > 0)
    _ = try Disk.walk(modules, root: project, device: s.st_dev, deleting: true)
    #expect(!fm.fileExists(atPath: modules))
    #expect(fm.fileExists(atPath: keep))
    #expect(fm.fileExists(atPath: project))
    // The target itself must never be a link.
    try fm.createSymbolicLink(atPath: modules, withDestinationPath: base)
    #expect(throws: Error.self) { try Disk.walk(modules, root: project, device: s.st_dev, deleting: true) }
    #expect(fm.fileExists(atPath: keep))
}

@MainActor @Test func sharedNamesAreNeverLeftovers() {
    for id in ["group.com.apple.mail", "com.apple.safari", "org.cups.printingprefs", "org.python.python",
               "net.java.openjdk.java", "org.sparkle-project.sparkle.autoupdate", "com.android.emulator"] {
        #expect(Disk.sharedID(id), "\(id)")
    }
    #expect(!Disk.sharedID("com.mmtestvendor.ghost"))
}

@Test func lockedFileDoesNotKeepTheRest() throws {
    let fm = FileManager.default
    let base = "/private/tmp/" + UUID().uuidString
    let cache = base + "/cache", locked = cache + "/b/locked.db"
    defer { chflags(locked, 0); try? fm.removeItem(atPath: base) }
    try fm.createDirectory(atPath: cache + "/a", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: cache + "/b", withIntermediateDirectories: true)
    for name in ["a/1.bin", "a/2.bin", "b/3.bin", "z.bin"] {
        try Data(count: 64 * 1024).write(to: URL(fileURLWithPath: cache + "/" + name))
    }
    try Data([1]).write(to: URL(fileURLWithPath: locked))
    #expect(chflags(locked, UInt32(UF_IMMUTABLE)) == 0)
    var s = stat()
    _ = lstat(cache, &s)
    do {
        _ = try Disk.walk(cache, root: base, device: s.st_dev, deleting: true)
        Issue.record("a locked file should be reported")
    } catch let partial as Disk.Partial {
        #expect(partial.freed >= 4 * 64 * 1024)
    }
    // Everything but the locked file and its folders is gone.
    #expect(!fm.fileExists(atPath: cache + "/a"))
    #expect(!fm.fileExists(atPath: cache + "/z.bin"))
    #expect(!fm.fileExists(atPath: cache + "/b/3.bin"))
    #expect(fm.fileExists(atPath: locked))
}

@Test func unreadablePreferencesAreNotBroken() throws {
    let fm = FileManager.default
    let folder = "/private/tmp/" + UUID().uuidString
    try fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
    defer { chmod(folder + "/private.plist", 0o600); try? fm.removeItem(atPath: folder) }
    try PropertyListSerialization.data(fromPropertyList: ["a": 1], format: .binary, options: 0)
        .write(to: URL(fileURLWithPath: folder + "/good.plist"))
    try Data("not a plist <<<".utf8).write(to: URL(fileURLWithPath: folder + "/broken.plist"))
    try PropertyListSerialization.data(fromPropertyList: ["b": 2], format: .xml, options: 0)
        .write(to: URL(fileURLWithPath: folder + "/private.plist"))
    chmod(folder + "/private.plist", 0) // like files macOS keeps private
    let broken = try Tune.fileTargets(in: folder, state: false)
    #expect(broken.map(\.label) == ["broken.plist"])
    #expect(broken.allSatisfy { $0.kind == .trash })
}
