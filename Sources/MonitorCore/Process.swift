import Foundation
import Probe

let home = FileManager.default.homeDirectoryForCurrentUser.path

public struct Failure: LocalizedError {
    public let errorDescription: String?
    public init(_ s: String) { errorDescription = s }
}

public func pathOf(_ pid: Int32) -> String {
    var buffer = [CChar](repeating: 0, count: 4096)
    return executablePath(pid, &buffer) > 0 ? String(cString: buffer) : ""
}

public func workingDirectory(_ pid: Int32) -> String {
    var buffer = [CChar](repeating: 0, count: 4096)
    return workingPath(pid, &buffer) > 0 ? String(cString: buffer) : ""
}

/// Runs a tool and returns its exit status and standard output.
func run(_ tool: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = arguments
    p.environment = ["LC_ALL": "C"]
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    try p.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

public struct Item: Identifiable, Hashable, Sendable {
    public let pid: Int32, parent: Int32, uid: UInt32
    /// CPU in percent of one core. Measured between two scans when possible, else `ps` average.
    public var cpu: Double
    /// Resident memory in MB.
    public var ram: Double
    /// Disk read and write rates in bytes per second (0 when unknown).
    public var diskRead = 0.0, diskWrite = 0.0
    public let age: String
    public var path: String
    public var start: UInt64
    public var reasons = [Reason]()
    public var ports = [String]()
    public var signer: Signer?
    /// launchd plist that starts this executable, if any.
    public var autostart: String?
    /// Where "Stop and delete" would move to the Trash; nil when not allowed.
    public var trashURL: URL? {
        didSet { trashIdentity = trashURL.flatMap { FileStamp($0.path) } }
    }
    private(set) var trashIdentity: FileStamp?
    public var trusted = false
    /// This process plus all its descendants, hidden ones included. Nil without descendants.
    public var group: Totals?
    /// Parent, grandparent… up to launchd, hidden processes included.
    public var ancestors = [Int32]()
    /// Child processes, filled only for the tree view.
    public var children: [Item]?

    public init(pid: Int32, parent: Int32, uid: UInt32, cpu: Double, ram: Double, age: String, path: String, start: UInt64) {
        self.pid = pid; self.parent = parent; self.uid = uid; self.cpu = cpu; self.ram = ram
        self.age = age; self.path = path; self.start = start
    }

    public var id: String { "\(pid)-\(start)" }
    public var name: String { (path as NSString).lastPathComponent }
    public var mine: Bool { uid == getuid() }
    public var disk: Double { diskRead + diskWrite }
    public var severity: Severity { Severity(reasons) }
    /// Trust follows the developer's Team ID, or the exact binary (cdhash) when unsigned/ad-hoc.
    public var trustKey: String {
        let who = signer?.developer == true ? signer?.team : nil
        return path + "|" + (who ?? signer?.cdhash ?? "unsigned")
    }

    public var controllable: Bool {
        mine && pid > 1 && pid != getpid() && start != 0 && path.hasPrefix("/") &&
        !["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"].contains(where: path.hasPrefix) &&
        !["loginwindow", "launchd", "Dock", "Finder", "SystemUIServer"].contains(name)
    }

    /// Still the same process: same PID, start time and executable.
    public var isLive: Bool { matches(start: birth(pid), path: pathOf(pid)) }

    func matches(start: UInt64, path: String) -> Bool {
        start != 0 && self.start == start && !path.isEmpty && self.path == path
    }

    /// Checks the disk, so call it off the main thread.
    public func resolveTrashTarget() -> URL? {
        guard controllable, !path.contains("/.Trash/"), !path.contains("/Library/"),
              !path.contains("/.app/"), !path.contains("/Contents/") || path.contains(".app/"),
              URL(fileURLWithPath: path).resolvingSymlinksInPath().path == path else { return nil }
        let parts = path.components(separatedBy: ".app/")
        if parts.count > 1 {
            let app = URL(fileURLWithPath: parts[0] + ".app")
            guard ["/Applications/", home + "/Applications/", home + "/Downloads/"].contains(where: app.path.hasPrefix),
                  let bundle = Bundle(url: app), bundle.executableURL?.path == path,
                  bundle.bundleIdentifier?.hasPrefix("com.apple.") == false else { return nil }
            return app
        }
        guard path.hasPrefix(home + "/Downloads/"), !path.contains("/.venv/"),
              !path.contains("/node_modules/"), !path.contains("/Pods/"),
              !["python", "node", "ruby", "java", "bash", "zsh", "sh", "perl", "php", "deno", "bun"].contains(where: name.lowercased().hasPrefix),
              (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        return URL(fileURLWithPath: path)
    }
}

/// Parses one line of `ps -o pid=,ppid=,uid=,pcpu=,rss=,etime=,comm=`.
public func parseProcessLine(_ line: some StringProtocol) -> Item? {
    let a = line.split(separator: " ", maxSplits: 6)
    guard a.count == 7, let pid = Int32(a[0]), let parent = Int32(a[1]),
          let uid = UInt32(a[2]), let cpu = Double(a[3]), let kb = Double(a[4]) else { return nil }
    let comm = String(a[6]).trimmingCharacters(in: .whitespaces)
    return Item(pid: pid, parent: parent, uid: uid, cpu: cpu, ram: kb / 1024, age: String(a[5]), path: comm, start: 0)
}

public func snapshot() throws -> [Item] {
    let (status, output) = try run("/bin/ps", ["-axww", "-o", "pid=,ppid=,uid=,pcpu=,rss=,etime=,comm="])
    guard status == 0 else { throw Failure(L("Không đọc được danh sách tiến trình.")) }
    let me = getuid()
    return output.split(separator: "\n").compactMap { line in
        guard var i = parseProcessLine(line) else { return nil }
        i.start = birth(i.pid)
        guard i.start != 0 || i.uid != me else { return nil } // exited, e.g. ps itself
        if i.uid == me {
            let real = pathOf(i.pid)
            if !real.isEmpty { i.path = real }
        }
        return i
    }
}

/// Shared only by readers. Keep the complete ps rows, including quiet and Apple helpers.
/// A scheduled scan refreshes them unless another reader just finished the same work.
/// Destructive operations always call snapshot() directly.
package final class ProcessSamples: @unchecked Sendable {
    package static let shared = ProcessSamples()
    private let lock = NSLock()
    private let now: () -> ContinuousClock.Instant
    private let collect: () throws -> [Item]
    private var latest: (at: ContinuousClock.Instant, rows: [Item])?

    init(now: @escaping () -> ContinuousClock.Instant = { .now },
         collect: @escaping () throws -> [Item] = snapshot) {
        self.now = now
        self.collect = collect
    }

    package func rows(refresh: Bool = false) throws -> [Item] {
        let requested = now()
        lock.lock(); defer { lock.unlock() }
        if let latest, now() <= latest.at + .seconds(1), !refresh || latest.at >= requested {
            return latest.rows
        }
        let rows = try collect()
        latest = (now(), rows)
        return rows
    }
}
