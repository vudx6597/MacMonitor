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
    /// MB, the app plus every process whose executable lives inside its bundle.
    public var ram = 0.0
    public var processes = 0

    public init(pid: Int32, name: String, bundle: String, windows: Int, hidden: Bool, active: Bool) {
        self.pid = pid; self.name = name; self.bundle = bundle
        self.windows = windows; self.hidden = hidden; self.active = active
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
        return OpenApp(pid: a.processIdentifier, name: a.localizedName ?? url.deletingPathExtension().lastPathComponent,
                       bundle: url.path, windows: windows[a.processIdentifier] ?? 0, hidden: a.isHidden, active: a.isActive)
    }
}

/// Adds up RAM per app. A process belongs to the innermost running bundle that contains it,
/// so an app nested inside another (Simulator inside Xcode) is not counted twice.
public func measure(_ apps: [OpenApp], _ rows: [Item]) -> [OpenApp] {
    let bundles = apps.map(\.bundle).sorted { $0.count > $1.count }
    var ram = [String: Double](), count = [String: Int]()
    for r in rows {
        guard let b = bundles.first(where: { r.path.hasPrefix($0 + "/") }) else { continue }
        ram[b, default: 0] += r.ram
        count[b, default: 0] += 1
    }
    return apps.map { a in
        var a = a
        a.ram = ram[a.bundle] ?? 0
        a.processes = count[a.bundle] ?? 0
        return a
    }.sorted { $0.ram > $1.ram }
}

/// The user's own processes outside any app bundle that hold a lot of RAM:
/// dev servers, language runtimes, command line tools left running.
public func looseProcesses(_ rows: [Item], minimum: Double = 150) -> [Item] {
    rows.filter { $0.controllable && $0.ram >= minimum && !$0.path.contains(".app/") }
        .sorted { $0.ram > $1.ram }
}

/// Quits apps the normal way (like ⌘Q, so they can ask to save) or forcefully,
/// then waits for them. Returns the apps that are still running.
@MainActor public func quit(_ apps: [OpenApp], force: Bool) async -> [OpenApp] {
    var waiting = [(OpenApp, NSRunningApplication)]()
    for a in apps {
        guard let r = NSRunningApplication(processIdentifier: a.pid), r.bundleURL?.path == a.bundle else { continue }
        _ = force ? r.forceTerminate() : r.terminate()
        waiting.append((a, r))
    }
    let deadline = Date().addingTimeInterval(force ? 3 : 8)
    while Date() < deadline, waiting.contains(where: { !$0.1.isTerminated }) {
        try? await Task.sleep(for: .milliseconds(150))
    }
    return waiting.filter { !$0.1.isTerminated }.map(\.0)
}

/// Thrown when the user closes the password dialog.
public struct Cancelled: LocalizedError {
    public init() {}
    public var errorDescription: String? { L("Đã huỷ nhập mật khẩu.") }
}


/// Gives back memory this process has freed but malloc still keeps around.
public func relieveOwnMemory() {
    malloc_zone_pressure_relief(nil, 0)
}
