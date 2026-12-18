import Foundation
import Probe

public enum Reason: Hashable, Sendable {
    case cpu, ram, trash, temporary
    case listening([String])
    case unverifiedDownload
    case unverifiedAutostart(String)

    /// CPU/RAM are about load; the rest are about where the program comes from.
    public var isResource: Bool { self == .cpu || self == .ram }

    public var text: String {
        switch self {
        case .cpu: L("CPU cao")
        case .ram: L("RAM cao")
        case .trash: L("Tệp hoặc thư mục làm việc nằm trong Thùng rác")
        case .temporary: L("Chạy từ thư mục tạm")
        case .listening(let ports): L("Mở cổng mạng ngoài localhost:") + " " + ports.joined(separator: ", ")
        case .unverifiedDownload: L("Chạy từ Downloads, chưa xác minh được nhà phát triển")
        case .unverifiedAutostart(let plist): String(format: L("Tự khởi động (%@), chưa xác minh được nhà phát triển"), plist)
        }
    }
}

public enum Severity: CaseIterable, Sendable {
    case normal, cpu, ram, both, review

    public init(_ reasons: [Reason]) {
        if reasons.contains(where: { !$0.isResource }) { self = .review }
        else if reasons.contains(.cpu) && reasons.contains(.ram) { self = .both }
        else if reasons.contains(.cpu) { self = .cpu }
        else if reasons.contains(.ram) { self = .ram }
        else { self = .normal }
    }

    public var text: String {
        switch self {
        case .normal: L("Chưa có cảnh báo")
        case .cpu: L("CPU cao")
        case .ram: L("RAM cao")
        case .both: L("CPU và RAM cao")
        case .review: L("Cần kiểm tra thêm")
        }
    }
}

public struct AppAlert: Hashable, Sendable {
    public let cpu, ram: Double
    public let processes: [String]

    public var summary: String { String(format: "%.0f MB · %.1f%% CPU", ram, cpu) }
}

public struct Rules: Sendable {
    public var cpuLimit: Int, ramLimit: Int, showAll: Bool
    public var perApp: Bool
    /// Trust keys (`Item.trustKey`). Trusted items keep CPU/RAM warnings only.
    public var trusted: Set<String>
    public init(cpuLimit: Int = 25, ramLimit: Int = 300, showAll: Bool = false, trusted: Set<String> = [], perApp: Bool = false) {
        self.perApp = perApp
        self.cpuLimit = cpuLimit; self.ramLimit = ramLimit; self.showAll = showAll; self.trusted = trusted
    }

    func apply(to rows: [Item]) -> [Item] {
        guard perApp else { return rows.compactMap { match($0) } }
        var bundles = [String: [Int]]()
        for (index, row) in rows.enumerated() {
            if let bundle = innermostBundle(row.path) { bundles[bundle, default: []].append(index) }
        }
        var grouped = rows
        var members = Set<Int>()
        for (bundle, indices) in bundles where indices.count > 1 {
            let cpu = indices.reduce(0.0) { $0 + rows[$1].cpu }
            let ram = indices.reduce(0.0) { $0 + rows[$1].ram }
            guard cpu >= Double(cpuLimit) || ram >= Double(ramLimit) else { continue }
            members.formUnion(indices)
            let executable = bundle + "/Contents/MacOS/"
            let pids = Set(indices.map { rows[$0].pid })
            let main = indices.first { rows[$0].path.hasPrefix(executable) && !pids.contains(rows[$0].parent) }
                ?? indices.first { rows[$0].path.hasPrefix(executable) }
                ?? indices.first { !pids.contains(rows[$0].parent) } ?? indices[0]
            grouped[main].appAlert = AppAlert(cpu: cpu, ram: ram, processes: indices.map {
                "\(rows[$0].name) (\(rows[$0].pid))"
            })
        }
        return grouped.indices.compactMap { match(grouped[$0], grouped: members.contains($0)) }
    }

    /// Keep the original order: existing reasons, CPU, RAM, then origin and network.
    func match(_ row: Item, after existing: Int = 0, grouped: Bool = false) -> Item? {
        var i = row
        if !grouped || i.appAlert != nil {
            if (i.appAlert?.ram ?? i.ram) >= Double(ramLimit) { i.reasons.insert(.ram, at: existing) }
            if (i.appAlert?.cpu ?? i.cpu) >= Double(cpuLimit) { i.reasons.insert(.cpu, at: existing) }
        }
        i.trusted = trusted.contains(i.trustKey)
        if i.trusted { i.reasons.removeAll { !$0.isResource } }
        return showAll || !i.reasons.isEmpty ? i : nil
    }
}

let systemPrefixes = ["/System/", "/bin/", "/sbin/", "/usr/bin/", "/usr/sbin/", "/usr/libexec/", "/Library/Apple/"]

/// Applies the warning rules. Apple's own code and system paths are never listed.
/// `signer` and `cwd` are injectable for tests; `checkAlive` drops rows whose PID was reused.
public func flagged(_ rows: [Item], rules: Rules = Rules(), ports: [Int32: Set<String>] = [:],
                    autostart: [String: String] = [:],
                    signer: (Item) -> Signer? = { codeSignature(of: $0.pid) },
                    cwd: (Int32) -> String = workingDirectory,
                    checkAlive: Bool = true,
                    trash: (Item) -> URL? = { $0.resolveTrashTarget() }) -> [Item] {
    let items = inspectedItems(rows, rules: rules.perApp ? nil : rules, ports: ports, autostart: autostart, signer: signer,
                   cwd: cwd, checkAlive: checkAlive, trash: trash)
    return rules.perApp ? rules.apply(to: items) : items
}

/// Without rules, collect every eligible process so a later filter needs no live probes.
func inspectedItems(_ rows: [Item], rules: Rules? = nil, ports: [Int32: Set<String>],
                    autostart: [String: String], signer: (Item) -> Signer?,
                    cwd: (Int32) -> String = workingDirectory, checkAlive: Bool = true,
                    trash: (Item) -> URL?) -> [Item] {
    rows.compactMap { row in
        var i = row
        guard i.pid > 1, i.pid != getpid(), i.path.hasPrefix("/"),
              !systemPrefixes.contains(where: i.path.hasPrefix) else { return nil }
        let sig = signer(i)
        guard sig?.apple != true else { return nil }
        i.signer = sig
        i.ports = (ports[i.pid] ?? []).sorted(by: portOrder)
        i.autostart = autostart[i.path]
        let verified = sig?.developer == true

        let dir = cwd(i.pid)
        if [i.path, dir].contains(where: { $0.contains("/.Trash/") || $0.hasSuffix("/.Trash") || $0.contains("/.Trashes/") }) {
            i.reasons.append(.trash)
        }
        if ["/tmp/", "/private/tmp/", "/var/tmp/", "/private/var/tmp/"].contains(where: i.path.hasPrefix) ||
            (i.path.hasPrefix("/private/var/folders/") && i.path.contains("/T/")) {
            i.reasons.append(.temporary)
        }
        if !i.ports.isEmpty { i.reasons.append(.listening(i.ports)) }
        if !verified && i.path.contains("/Downloads/") { i.reasons.append(.unverifiedDownload) }
        if !verified, let plist = i.autostart { i.reasons.append(.unverifiedAutostart((plist as NSString).lastPathComponent)) }

        if let rules {
            guard let match = rules.match(i, after: row.reasons.count) else { return nil }
            i = match
        }
        if checkAlive { guard i.start == 0 || birth(i.pid) == i.start else { return nil } }
        i.trashURL = trash(i)
        return i
    }
}
