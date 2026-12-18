import AppKit
import CoreGraphics
import Probe

/// What macOS itself reports about memory, like the graph colour in Activity Monitor.
public enum Pressure: Int, Hashable, Sendable {
    case normal = 1, warning = 2, critical = 4
    public var text: String {
        switch self {
        case .normal: L("Bình thường")
        case .warning: L("Cao")
        case .critical: L("Nghiêm trọng")
        }
    }
}

public func memoryPressure() -> Pressure {
    var level: Int32 = 0
    var size = MemoryLayout<Int32>.size
    guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .normal }
    return Pressure(rawValue: Int(level)) ?? .normal
}

/// Memory fields only (no CPU or disk rates), cheap enough to call before and after a clean.
public func memorySample() -> SystemSample {
    var s = SystemSample()
    var m = MemoryInfo()
    if memoryInfo(&m) == 0 {
        s.memoryTotal = m.total; s.memoryApp = m.app; s.memoryWired = m.wired
        s.memoryCompressed = m.compressed; s.memoryCached = m.cached
        s.swapTotal = m.swapTotal; s.swapUsed = m.swapUsed
    }
    s.pressure = memoryPressure()
    return s
}

/// A regular app (Dock icon) with the RAM of everything inside its bundle: helpers, renderers, GPU processes…
public struct OpenApp: Identifiable, Hashable, Sendable {
    public let pid: Int32, name: String, bundle: String
    public let windows: Int, hidden: Bool, active: Bool
    private let start: UInt64, executable: String
    /// MB, the app plus every process whose executable lives inside its bundle.
    public var ram = 0.0
    public var processes = 0

    public init(pid: Int32, name: String, bundle: String, windows: Int, hidden: Bool, active: Bool,
                start: UInt64 = 0, executable: String = "") {
        self.pid = pid; self.name = name; self.bundle = bundle
        self.windows = windows; self.hidden = hidden; self.active = active
        self.start = start; self.executable = executable
    }

    func matches(start: UInt64, executable: String) -> Bool {
        start != 0 && start == self.start && !executable.isEmpty && executable == self.executable
    }

    public var id: Int32 { pid }
    /// Not in front and nothing on screen: likely forgotten.
    public var background: Bool { !active && (hidden || windows == 0) }
}

/// Apps never offered for quitting: the desktop itself and this app.
let keepRunning: Set<String> = ["com.apple.finder", "com.apple.dock", "com.apple.loginwindow", "com.apple.systemuiserver"]

@MainActor public func runningApps() -> [OpenApp] {
    var windows = [Int32: Int]()
    if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
        for w in list where (w[kCGWindowLayer as String] as? Int) == 0 {
            if let pid = w[kCGWindowOwnerPID as String] as? Int32 { windows[pid, default: 0] += 1 }
        }
    }
    let me = getpid()
    return NSWorkspace.shared.runningApplications.compactMap { a in
        guard a.activationPolicy == .regular, a.processIdentifier != me, !a.isTerminated,
              let url = a.bundleURL, !keepRunning.contains(a.bundleIdentifier ?? "") else { return nil }
        let pid = a.processIdentifier
        return OpenApp(pid: pid, name: a.localizedName ?? url.deletingPathExtension().lastPathComponent,
                       bundle: url.path, windows: windows[pid] ?? 0, hidden: a.isHidden, active: a.isActive,
                       start: birth(pid), executable: pathOf(pid))
    }
}

/// Walk from the innermost bundle out to the first eligible owner.
func innermostBundle(_ path: String, eligible: (String) -> Bool = { _ in true }) -> String? {
    var end = path.endIndex
    while let range = path.range(of: ".app/", options: .backwards, range: path.startIndex..<end) {
        let bundle = String(path[..<path.index(before: range.upperBound)])
        if eligible(bundle) { return bundle }
        end = range.lowerBound
    }
    return nil
}

/// Adds up RAM per app. A process belongs to the innermost running bundle that contains it,
/// so an app nested inside another (Simulator inside Xcode) is not counted twice.
public func measure(_ apps: [OpenApp], _ rows: [Item]) -> [OpenApp] {
    let bundles = Dictionary(grouping: apps, by: \.bundle)
    var ram = [Int32: Double](), count = [Int32: Int]()
    for r in rows {
        guard let bundle = innermostBundle(r.path, eligible: { bundles[$0] != nil }), let matches = bundles[bundle] else { continue }
        // Multiple instances can share a bundle. Attribute each helper to just one instance.
        let owner = matches.first { $0.pid == r.pid } ?? matches.first { $0.pid == r.parent } ?? matches[0]
        ram[owner.pid, default: 0] += r.ram
        count[owner.pid, default: 0] += 1
    }
    return apps.map { a in
        var a = a
        a.ram = ram[a.pid] ?? 0
        a.processes = count[a.pid] ?? 0
        return a
    }.sorted { $0.ram > $1.ram }
}

/// The user's own processes outside any app bundle that hold a lot of RAM:
/// dev servers, language runtimes, command line tools left running.
public func looseProcesses(_ rows: [Item], minimum: Double = 150) -> [Item] {
    rows.filter { $0.controllable && $0.ram >= minimum && !$0.path.contains(".app/") }
        .sorted { $0.ram > $1.ram }
}

public typealias QuitResult = (quit: [String], stubborn: [OpenApp], failures: [String])

/// Only offer force quit for apps we verified and actually asked to quit.
@MainActor public func quit(_ apps: [OpenApp], force: Bool) async -> QuitResult {
    var waiting = [(OpenApp, NSRunningApplication)]()
    var result: QuitResult = ([], [], [])
    for a in apps {
        guard a.pid > 1, a.pid != getpid(), let r = NSRunningApplication(processIdentifier: a.pid),
              !r.isTerminated, r.activationPolicy == .regular, !keepRunning.contains(r.bundleIdentifier ?? ""),
              r.bundleURL?.path == a.bundle, a.matches(start: birth(a.pid), executable: pathOf(a.pid)) else {
            result.failures.append(a.name + ": " + L("Tiến trình đã thay đổi hoặc được bảo vệ."))
            continue
        }
        let sent = force ? r.forceTerminate() : r.terminate()
        if sent { waiting.append((a, r)) }
        else { result.stubborn.append(a) }
    }
    let deadline = Date().addingTimeInterval(force ? 3 : 8)
    while Date() < deadline, waiting.contains(where: { !$0.1.isTerminated }) {
        try? await Task.sleep(for: .milliseconds(150))
    }
    for (app, running) in waiting {
        if running.isTerminated { result.quit.append(app.name) }
        else { result.stubborn.append(app) }
    }
    return result
}

/// Thrown when the user closes the password dialog.
public struct Cancelled: LocalizedError {
    public init() {}
    public var errorDescription: String? { L("Đã huỷ nhập mật khẩu.") }
}

public struct MemoryReport: Equatable, Sendable {
    public enum Status: Sendable { case success, partial, cancelled, failed }

    public private(set) var quit = [String](), stopped = [String](), failures = [String]()
    public private(set) var stubborn = [OpenApp]()
    public private(set) var purged = false, cancelled = false
    /// Signed, machine-wide observation, independent of the outcome of each requested action.
    public var freeChange: Int64?

    public init() {}

    public var status: Status {
        let failed = !failures.isEmpty || !stubborn.isEmpty
        if purged || !quit.isEmpty || !stopped.isEmpty {
            return failed || cancelled ? .partial : .success
        }
        return cancelled && !failed ? .cancelled : .failed
    }

    public var title: String {
        switch status {
        case .success: L("Xong")
        case .partial: L("Hoàn thành một phần")
        case .cancelled: L("Đã huỷ")
        case .failed: L("Thất bại")
        }
    }

    public var actions: [String] {
        var parts = [String]()
        if !quit.isEmpty { parts.append(String(format: L("thoát %d ứng dụng"), quit.count)) }
        if !stopped.isEmpty { parts.append(String(format: L("dừng %d tiến trình"), stopped.count)) }
        if purged { parts.append(L("đã xoá bộ nhớ đệm")) }
        return parts
    }

    @MainActor public static func run(apps: [OpenApp] = [], processes: [Item] = [], force: Bool = false,
                                      purge: Bool, quitApps: @MainActor ([OpenApp], Bool) async -> QuitResult = MonitorCore.quit,
                                      stop: (Request) async throws -> Void = perform,
                                      purgeCache: @MainActor () async throws -> Void) async -> MemoryReport {
        var r = MemoryReport()
        if !apps.isEmpty {
            (r.quit, r.stubborn, r.failures) = await quitApps(apps, force)
        }
        for p in processes {
            do { try await stop(Request(p, .stop)); r.stopped.append(p.name) }
            catch { r.failures.append(p.name + ": " + error.localizedDescription) }
        }
        if purge {
            do { try await purgeCache(); r.purged = true }
            catch is Cancelled { r.cancelled = true }
            catch { r.failures.append(error.localizedDescription) }
        }
        return r
    }
}
