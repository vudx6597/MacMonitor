import Foundation

public struct ExportRow: Codable, Sendable {
    public let pid: Int32, parent: Int32, name: String, path: String
    public let cpuPercent: Double, ramMB: Double, diskReadBps: Double, diskWriteBps: Double
    public let age: String, reasons: [String], ports: [String]
    public let signature: String, team: String?, autostart: String?, trusted: Bool

    public init(_ i: Item) {
        pid = i.pid; parent = i.parent; name = i.name; path = i.path
        cpuPercent = (i.cpu * 10).rounded() / 10; ramMB = (i.ram * 10).rounded() / 10
        diskReadBps = i.diskRead.rounded(); diskWriteBps = i.diskWrite.rounded()
        age = i.age; reasons = i.reasons.map(\.text); ports = i.ports
        signature = i.signer?.summary ?? L("Không đọc được chữ ký"); team = i.signer?.team
        autostart = i.autostart; trusted = i.trusted
    }
}

public func exportJSON(_ items: [Item]) throws -> Data {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try e.encode(items.map(ExportRow.init))
}

public func exportCSV(_ items: [Item]) -> String {
    func cell(_ s: String) -> String {
        s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }
    let header = "pid,parent,name,path,cpu_percent,ram_mb,disk_read_bps,disk_write_bps,age,reasons,ports,signature,team,autostart,trusted"
    let lines = items.map(ExportRow.init).map { (r: ExportRow) -> String in
        var cells: [String] = [String(r.pid), String(r.parent), r.name, r.path]
        cells += [String(r.cpuPercent), String(r.ramMB), String(Int(r.diskReadBps)), String(Int(r.diskWriteBps))]
        cells += [r.age, r.reasons.joined(separator: "; "), r.ports.joined(separator: "; ")]
        cells += [r.signature, r.team ?? "", r.autostart ?? "", String(r.trusted)]
        return cells.map(cell).joined(separator: ",")
    }
    return ([header] + lines).joined(separator: "\n") + "\n"
}
