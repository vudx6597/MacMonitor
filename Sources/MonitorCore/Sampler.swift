import Foundation
import Probe

public struct Point: Hashable, Sendable, Identifiable {
    public let time: Date, cpu: Double, ram: Double, disk: Double
    public var id: Date { time }
}

public struct Scan: Sendable {
    public let items: [Item]
    public let history: [String: [Point]]
    public let system: SystemSample
    public let systemHistory: [SystemSample]
    /// False when lsof could not run, so open ports are unknown this round.
    public let portsAvailable: Bool
}

/// Includes quiet processes and their origin/network findings, before thresholds or trust.
public struct RawSample: Sendable {
    let unfiltered: Scan

    public func applying(_ rules: Rules) -> Scan {
        let items = unfiltered.items.compactMap { rules.match($0) }
        return Scan(items: items, history: unfiltered.history, system: unfiltered.system,
                    systemHistory: unfiltered.systemHistory, portsAvailable: unfiltered.portsAvailable)
    }
}

/// Holds what must survive between scans: CPU/disk counters for rates,
/// signature cache (checked once per process) and short history for charts.
public final class Sampler: @unchecked Sendable {
    public static let keep = 60
    private let lock = NSLock()
    private var counters = [String: (usage: ProcUsage, at: UInt64)]()
    private var signers = [String: Signer?]()
    private var history = [String: [Point]]()
    private var systemHistory = [SystemSample]()
    private var trash = [String: URL?]()
    private var launches = [String: String]()
    private var dates = [Date?]()
    private var refreshed = Date.distantPast
    private let system = SystemProbe()

    public init() {}

    public func scan(_ rules: Rules) throws -> Scan {
        try collect().applying(rules)
    }

    public func collect() throws -> RawSample {
        lock.lock(); defer { lock.unlock() }
        var rows = try snapshot()
        let now = DispatchTime.now().uptimeNanoseconds
        var next = [String: (usage: ProcUsage, at: UInt64)]()
        for k in rows.indices {
            var u = ProcUsage()
            guard usageOf(rows[k].pid, &u) == 0 else { continue }  // other users: keep ps values
            let id = rows[k].id
            if let p = counters[id], now > p.at, u.cpu >= p.usage.cpu {
                let seconds = Double(now - p.at) / 1e9
                rows[k].cpu = Double(u.cpu - p.usage.cpu) / Double(now - p.at) * 100
                rows[k].diskRead = Double(u.read &- p.usage.read) / seconds
                rows[k].diskWrite = Double(u.written &- p.usage.written) / seconds
            }
            next[id] = (u, now)
        }
        counters = next

        let totals = groupTotals(rows)
        let ports = listeners()
        let modified = launchDirectories.map { (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date }
        if dates != modified || Date().timeIntervalSince(refreshed) >= 60 {
            launches = autostartEntries()
            dates = modified
            refreshed = Date()
        }
        var eligible = Set<String>()
        var items = inspectedItems(rows, ports: ports ?? [:], autostart: launches, signer: { row in
            eligible.insert(row.id)
            if let cached = self.signers[row.id] { return cached }
            let s = codeSignature(of: row.pid)
            self.signers.updateValue(s, forKey: row.id)
            return s
        }, trash: { item in
            if let hit = self.trash[item.id] { return hit }
            let url = item.resolveTrashTarget()
            self.trash.updateValue(url, forKey: item.id)
            return url
        })

        let parents = Dictionary(rows.map { ($0.pid, $0.parent) }, uniquingKeysWith: { a, _ in a })
        for k in items.indices {
            if let t = totals[items[k].pid], t.count > 0 { items[k].group = t }
            items[k].ancestors = ancestors(of: items[k].pid, parents: parents)
        }

        let live = Set(rows.map(\.id))
        signers = signers.filter { live.contains($0.key) }
        let date = Date()
        var nextHistory = [String: [Point]]()
        trash = trash.filter { live.contains($0.key) }
        for r in rows where eligible.contains(r.id) && signers[r.id]??.apple != true {
            var points = history[r.id] ?? []
            points.append(Point(time: date, cpu: r.cpu, ram: r.ram, disk: r.disk))
            nextHistory[r.id] = Array(points.suffix(Self.keep))
        }
        history = nextHistory

        let sys = system.sample()
        systemHistory = Array((systemHistory + [sys]).suffix(Self.keep))
        return RawSample(unfiltered: Scan(items: items, history: history, system: sys,
                                          systemHistory: systemHistory, portsAvailable: ports != nil))
    }
}
