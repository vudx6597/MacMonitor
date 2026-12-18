import SwiftUI
import UserNotifications
import MonitorCore

/// Shared state for the window and the menu bar: runs the scan loop every 5 or 15 seconds.
@MainActor @Observable final class Monitor {
    let cleanModel = CleanModel()
    let projectsModel = ProjectsModel()
    let analyzeModel = AnalyzeModel()
    let uninstallModel = UninstallModel()
    let optimizeModel = OptimizeModel()
    private(set) var revision = 0
    private(set) var topRAM = 1.0
    private(set) var orderedWarnings = [Item]()
    var items = [Item]() {
        didSet {
            revision += 1
            topRAM = max(1, items.lazy.map(\.ram).max() ?? 1)
            warnings = items.filter { !$0.reasons.isEmpty }
            orderedWarnings = warnings.sorted { ($0.severity == .review ? 0 : 1, -$0.cpu) < ($1.severity == .review ? 0 : 1, -$1.cpu) }
        }
    }
    var history = [String: [Point]]()
    var system: SystemSample?
    var systemHistory = [SystemSample]()
    var scanned = false
    var portsAvailable = true
    var status = L("Đang lấy mẫu…")
    var selection: String?
    /// The main window is on screen: sample every 5 s, otherwise every 15 s for the menu bar.
    var dashboardVisible = false { didSet { loop.dashboardVisible = dashboardVisible } }
    /// A RAM or disk clean is running (shared by the menu bar and the cleaner window).
    var cleaning = false
    var lastClean: MemoryReport?

    var cpuLimit: Int { didSet { defaults.set(cpuLimit, forKey: "cpuLimit"); refilter() } }
    var perApp: Bool { didSet { defaults.set(perApp, forKey: "perApp"); refilter() } }
    var ramLimit: Int { didSet { defaults.set(ramLimit, forKey: "ramLimit"); refilter() } }
    var showAll = false { didSet { selection = nil; refilter() } }
    var paused = false { didSet { loop.paused = paused } }
    var notify: Bool { didSet { defaults.set(notify, forKey: "notify"); if notify { askPermission() } } }
    var language: Int {
        didSet {
            Language.current = language
            defaults.set(Language.codes[language], forKey: "interfaceLanguage")
            status = intro
        }
    }
    private(set) var trusted: Set<String>

    /// Items that currently carry a warning (trusted ones keep CPU/RAM warnings only).
    private(set) var warnings = [Item]()

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let sampler = Sampler()
    @ObservationIgnored private lazy var loop = SamplingLoop(collect: { [sampler] in
        try await Task.detached(priority: .utility) { try sampler.collect() }.value
    }, receive: { [weak self] result in
        self?.receive(result)
    })
    @ObservationIgnored private var latest: RawSample?
    @ObservationIgnored private var scanError: String?
    @ObservationIgnored private var notified = Set<String>()
    @ObservationIgnored private var firstScan = true

    @ObservationIgnored private var wakeObserver: NSObjectProtocol?

    deinit {
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }

    init() {
        cpuLimit = defaults.object(forKey: "cpuLimit") as? Int ?? 25
        perApp = defaults.bool(forKey: "perApp")
        ramLimit = defaults.object(forKey: "ramLimit") as? Int ?? 300
        notify = defaults.object(forKey: "notify") as? Bool ?? true
        trusted = Set(defaults.stringArray(forKey: "trusted") ?? [])
        language = Language.current
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshIfRunning() }
        }
        if notify { askPermission() }
        refresh()
    }

    func refresh() { loop.refresh() }

    func refreshIfRunning() { if !paused { refresh() } }

    func toggleTrust(_ item: Item) {
        if trusted.contains(item.trustKey) { trusted.remove(item.trustKey) } else { trusted.insert(item.trustKey) }
        defaults.set(Array(trusted).sorted(), forKey: "trusted")
        refilter()
    }

    func isTrusted(_ item: Item) -> Bool { trusted.contains(item.trustKey) }

    /// purge needs root. Until the user decides, ask once whether it may run without a password
    /// (one prompt, then never again) instead of asking for the password on every clean.
    /// Returns false when purge already ran with the new rule; throws `Cancelled` when the user says no.
    private func purgeAllowed() async throws -> Bool {
        if QuickPurge.enabled || UserDefaults.standard.bool(forKey: "purgeAskedOnce") { return true }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Dọn RAM không cần mật khẩu?")
        alert.informativeText = L("Lệnh purge cần quyền quản trị nên macOS hỏi mật khẩu mỗi lần. Cho phép thì chỉ nhập mật khẩu lần này; sau đó chỉ riêng lệnh purge chạy không cần mật khẩu. Có thể tắt lại trong mục Dọn RAM.")
        alert.addButton(withTitle: L("Cho phép"))
        alert.addButton(withTitle: L("Chỉ lần này"))
        alert.addButton(withTitle: L("Huỷ"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = L("Không hỏi lại")
        let answer = alert.runModal()
        if alert.suppressionButton?.state == .on { UserDefaults.standard.set(true, forKey: "purgeAskedOnce") }
        switch answer {
        case .alertFirstButtonReturn:
            try await QuickPurge.enable(purgeNow: true)
            return false
        case .alertSecondButtonReturn:
            return true
        default:
            throw Cancelled()
        }
    }

    /// Runs only the selected actions, then measures the change in free RAM.
    func cleanMemory(apps: [OpenApp] = [], processes: [Item] = [], purge: Bool, force: Bool = false) async -> MemoryReport {
        guard !cleaning else { return MemoryReport() }
        cleaning = true
        defer { cleaning = false }
        status = L("Đang dọn RAM…")
        let before = memorySample()
        var r = await MemoryReport.run(apps: apps, processes: processes, force: force, purge: purge) {
            if try await purgeAllowed() { try await purgeDiskCache() }
        }
        if r.status == .success || r.status == .partial {
            try? await Task.sleep(for: .seconds(1)) // quitting apps hand their pages back gradually
            let after = memorySample()
            if before.memoryTotal > 0 && after.memoryTotal > 0 {
                r.freeChange = Int64(after.memoryFree) - Int64(before.memoryFree)
                system = afterWithDisk(after)
            }
        }
        lastClean = r
        status = r.summary
        return r
    }

    private func afterWithDisk(_ memory: SystemSample) -> SystemSample {
        var s = system ?? SystemSample()
        s.memoryTotal = memory.memoryTotal
        s.memoryApp = memory.memoryApp
        s.memoryWired = memory.memoryWired
        s.memoryCompressed = memory.memoryCompressed
        s.memoryCached = memory.memoryCached
        s.pressure = memory.pressure
        s.swapUsed = memory.swapUsed
        s.swapTotal = memory.swapTotal
        return s
    }

    private var rules: Rules {
        Rules(cpuLimit: cpuLimit, ramLimit: ramLimit, showAll: showAll, trusted: trusted, perApp: perApp)
    }

    private func refilter() {
        if let latest { items = latest.applying(rules).items }
    }

    private func receive(_ result: Result<RawSample, Error>) {
        let raw: RawSample
        do { raw = try result.get() }
        catch {
            status = error.localizedDescription
            scanError = status
            return
        }
        latest = raw
        let scan = raw.applying(rules) // Filters may have changed during collection.
        items = scan.items
        history = scan.history
        system = scan.system
        systemHistory = scan.systemHistory
        portsAvailable = scan.portsAvailable
        scanned = true
        if firstScan || status == scanError { status = intro }
        scanError = nil
        // Notify once per process, only for origin/network warnings (CPU spikes would be noise).
        let review = items.filter { $0.severity == .review }
        if !firstScan && notify {
            for i in review where !notified.contains(i.id) { post(i) }
        }
        notified.formUnion(review.map(\.id))
        notified.formIntersection(items.map(\.id)) // forget processes that are gone
        firstScan = false
    }

    private var intro: String {
        String(format: L("Đã ẩn tiến trình của Apple · CPU tiến trình: 100%% = một lõi (máy có %d lõi)"), ProcessInfo.processInfo.activeProcessorCount)
    }

    // Notifications need an app bundle; `swift run` has none.
    private var canNotify: Bool { Bundle.main.bundleIdentifier != nil }

    private func askPermission() {
        guard canNotify else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func post(_ i: Item) {
        guard canNotify else { return }
        let content = UNMutableNotificationContent()
        content.title = "BoltScope: \(i.name)"
        content.body = i.reasons.map(\.text).joined(separator: "\n")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: i.id, content: content, trigger: nil))
    }
}

extension MemoryReport {
    var summary: String { ([title] + details).joined(separator: " · ") }

    var details: [String] {
        var parts = actions
        if cancelled && status != .cancelled { parts.append(L("Đã huỷ nhập mật khẩu.")) }
        if let freeChange {
            let change = (freeChange > 0 ? "+" : "") + bytes(freeChange, memory: true)
            parts.append(String(format: L("Thay đổi RAM trống: %@"), change))
        }
        return parts
    }
}

extension Severity {
    var tint: Color {
        switch self {
        case .normal: .teal
        case .cpu: .orange
        case .ram: .purple
        case .both: .red
        case .review: .pink
        }
    }
    var symbol: String {
        switch self {
        case .normal: "circle"
        case .cpu: "cpu"
        case .ram: "memorychip"
        case .both: "flame.fill"
        case .review: "exclamationmark.triangle.fill"
        }
    }
}

func bytes(_ n: some BinaryInteger, memory: Bool = false) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: memory ? .memory : .file)
}

func rate(_ n: Double?) -> String {
    guard let n else { return "—" }
    return bytes(Int64(n.rounded())) + "/s"
}
