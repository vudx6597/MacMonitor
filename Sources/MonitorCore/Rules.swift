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

public struct Rules: Sendable {
    public var cpuLimit: Int, ramLimit: Int, showAll: Bool
    /// Trust keys (`Item.trustKey`). Trusted items keep CPU/RAM warnings only.
    public var trusted: Set<String>
    public init(cpuLimit: Int = 25, ramLimit: Int = 300, showAll: Bool = false, trusted: Set<String> = []) {
        self.cpuLimit = cpuLimit; self.ramLimit = ramLimit; self.showAll = showAll; self.trusted = trusted
    }

    /// Keep the original order: existing reasons, CPU, RAM, then origin and network.
    func match(_ row: Item, after existing: Int = 0) -> Item? {
        var i = row
        if i.ram >= Double(ramLimit) { i.reasons.insert(.ram, at: existing) }
        if i.cpu >= Double(cpuLimit) { i.reasons.insert(.cpu, at: existing) }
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
    inspectedItems(rows, rules: rules, ports: ports, autostart: autostart, signer: signer,
                   cwd: cwd, checkAlive: checkAlive, trash: trash)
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
