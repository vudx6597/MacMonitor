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

/// A PID can be reused, and exec can change the binary without changing the start time.
/// Carry forward a record only when all three fields still match.
struct ProcessCache {
    private struct Record {
        let start: UInt64, path: String
        var counters: (usage: ProcUsage, at: UInt64)?
        // Outer nil means not checked yet. A negative lookup is also cacheable.
        var signer: Signer??
        var target: URL??
        var points = [Point]()
    }
    private var records = [Int32: Record]()

    mutating func update(_ rows: inout [Item], at now: UInt64, usage: (Int32) -> ProcUsage?) {
        var next = [Int32: Record]()
        for k in rows.indices {
            let row = rows[k]
            guard row.start != 0, !row.path.isEmpty else { continue }
            var record = Record(start: row.start, path: row.path)
            if let old = records[row.pid], row.matches(start: old.start, path: old.path) { record = old }
            let current = usage(row.pid)
            if let u = current, let p = record.counters, now > p.at {
                if u.cpu >= p.usage.cpu {
                    rows[k].cpu = Double(u.cpu - p.usage.cpu) / Double(now - p.at) * 100
                }
                let seconds = Double(now - p.at) / 1e9
                rows[k].diskRead = diskRate(u.read, since: p.usage.read, seconds: seconds) ?? 0
                rows[k].diskWrite = diskRate(u.written, since: p.usage.written, seconds: seconds) ?? 0
            }
            record.counters = current.map { ($0, now) }
            next[row.pid] = record
        }
        records = next
    }

    mutating func signer(_ row: Item, read: (Int32) -> Signer? = codeSignature) -> Signer? {
        if let hit = records[row.pid]?.signer { return hit }
        let value = read(row.pid)
        records[row.pid]?.signer = .some(value)
        return value
    }

    mutating func target(_ row: Item, resolve: (Item) -> URL? = { $0.resolveTrashTarget() }) -> URL? {
        if let hit = records[row.pid]?.target { return hit }
        let value = resolve(row)
        records[row.pid]?.target = .some(value)
        return value
    }

    mutating func history(_ row: Item, at date: Date) -> [Point] {
        var points = records[row.pid]?.points ?? []
        points.append(Point(time: date, cpu: row.cpu, ram: row.ram, disk: row.disk))
        let recent = Array(points.suffix(Sampler.keep))
        records[row.pid]?.points = recent
        return recent
    }
}

/// Holds process and system measurements across scans.
public final class Sampler: @unchecked Sendable {
    public static let keep = 60
    private let lock = NSLock()
    private var cache = ProcessCache()
    private var systemHistory = [SystemSample]()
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
        var rows = try ProcessSamples.shared.rows(refresh: true)
        cache.update(&rows, at: DispatchTime.now().uptimeNanoseconds) { pid in
            var u = ProcUsage()
            return usageOf(pid, &u) == 0 ? u : nil  // other users: keep ps values
        }

        let totals = groupTotals(rows)
        let ports = listeners(rows)
        let modified = launchDirectories.map { (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date }
        if dates != modified || Date().timeIntervalSince(refreshed) >= 60 {
            launches = autostartEntries()
            dates = modified
            refreshed = Date()
        }
        var items = inspectedItems(rows, ports: ports ?? [:], autostart: launches,
                                   signer: { cache.signer($0) }, trash: { cache.target($0) })

        let parents = Dictionary(rows.map { ($0.pid, $0.parent) }, uniquingKeysWith: { a, _ in a })
        let date = Date()
        var history = [String: [Point]]()
        for k in items.indices {
            if let t = totals[items[k].pid], t.count > 0 { items[k].group = t }
            items[k].ancestors = ancestors(of: items[k].pid, parents: parents)
            history[items[k].id] = cache.history(items[k], at: date)
        }

        let sys = system.sample()
        systemHistory = Array((systemHistory + [sys]).suffix(Self.keep))
        return RawSample(unfiltered: Scan(items: items, history: history, system: sys,
                                          systemHistory: systemHistory, portsAvailable: ports != nil))
    }
}
