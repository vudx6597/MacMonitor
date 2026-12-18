import SwiftUI
import UserNotifications
import MonitorCore

/// Shared state for the window and the menu bar: runs the scan loop every 5 seconds.
@MainActor @Observable final class Monitor {
    var items = [Item]()
    var history = [String: [Point]]()
    var system: SystemSample?
    var systemHistory = [SystemSample]()
    var scanned = false
    var portsAvailable = true
    var status = L("Đang lấy mẫu…")
    var selection: String?

    var cpuLimit: Int { didSet { defaults.set(cpuLimit, forKey: "cpuLimit"); restart() } }
    var ramLimit: Int { didSet { defaults.set(ramLimit, forKey: "ramLimit"); restart() } }
    var showAll = false { didSet { selection = nil; restart() } }
    var paused = false { didSet { restart() } }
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
    var warnings: [Item] { items.filter { !$0.reasons.isEmpty } }

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let sampler = Sampler()
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var notified = Set<String>()
    @ObservationIgnored private var firstScan = true

    init() {
        cpuLimit = defaults.object(forKey: "cpuLimit") as? Int ?? 25
        ramLimit = defaults.object(forKey: "ramLimit") as? Int ?? 300
        notify = defaults.object(forKey: "notify") as? Bool ?? true
        trusted = Set(defaults.stringArray(forKey: "trusted") ?? [])
        language = Language.current
        if notify { askPermission() }
        restart()
    }

    func refresh() { restart() }

    func toggleTrust(_ item: Item) {
        if trusted.contains(item.trustKey) { trusted.remove(item.trustKey) } else { trusted.insert(item.trustKey) }
        defaults.set(Array(trusted).sorted(), forKey: "trusted")
        restart()
    }

    func isTrusted(_ item: Item) -> Bool { trusted.contains(item.trustKey) }

    /// Restarting cancels the sleeping loop, so pause really stops sampling.
    private func restart() {
        loop?.cancel()
        guard !paused else { return }
        let rules = Rules(cpuLimit: cpuLimit, ramLimit: ramLimit, showAll: showAll, trusted: trusted)
        let sampler = sampler
        loop = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    let scan = try await Task.detached(priority: .utility) { try sampler.scan(rules) }.value
                    if Task.isCancelled { return }
                    self?.apply(scan)
                } catch {
                    self?.status = error.localizedDescription
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func apply(_ scan: Scan) {
        items = scan.items
        history = scan.history
        system = scan.system
        systemHistory = scan.systemHistory
        portsAvailable = scan.portsAvailable
        scanned = true
        if firstScan { status = intro }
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
        content.title = "MacMonitor: \(i.name)"
        content.body = i.reasons.map(\.text).joined(separator: "\n")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: i.id, content: content, trigger: nil))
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
