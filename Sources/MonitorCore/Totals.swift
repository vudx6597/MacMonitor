import Foundation

/// Usage summed over a process and its descendants.
public struct Totals: Hashable, Sendable {
    public var cpu = 0.0, ram = 0.0, diskRead = 0.0, diskWrite = 0.0
    /// Number of descendants (children, grandchildren…), not counting the process itself.
    public var count = 0

    public init(cpu: Double = 0, ram: Double = 0, diskRead: Double = 0, diskWrite: Double = 0, count: Int = 0) {
        self.cpu = cpu; self.ram = ram; self.diskRead = diskRead; self.diskWrite = diskWrite; self.count = count
    }

    public var disk: Double { diskRead + diskWrite }
}

/// Parent chain of a PID (nearest first), stopping at launchd or a cycle.
public func ancestors(of pid: Int32, parents: [Int32: Int32]) -> [Int32] {
    var chain = [Int32](), seen: Set<Int32> = [pid]
    var current = pid
    while let p = parents[current], p > 0, seen.insert(p).inserted {
        chain.append(p)
        current = p
    }
    return chain
}

/// Totals for every PID over all rows, so a parent's sum includes children that are
/// filtered out of the list (Apple helpers, processes without warnings).
public func groupTotals(_ rows: [Item]) -> [Int32: Totals] {
    var byPID = [Int32: Item](), kids = [Int32: [Int32]]()
    for r in rows {
        byPID[r.pid] = r
        if r.parent != r.pid { kids[r.parent, default: []].append(r.pid) }
    }
    var memo = [Int32: Totals](), visiting = Set<Int32>()
    func total(_ pid: Int32) -> Totals? {
        if let done = memo[pid] { return done }
        guard let r = byPID[pid], visiting.insert(pid).inserted else { return nil } // unknown or a cycle
        var t = Totals(cpu: r.cpu, ram: r.ram, diskRead: r.diskRead, diskWrite: r.diskWrite)
        for k in kids[pid] ?? [] {
            guard let c = total(k) else { continue }
            t.cpu += c.cpu; t.ram += c.ram; t.diskRead += c.diskRead; t.diskWrite += c.diskWrite
            t.count += c.count + 1
        }
        memo[pid] = t
        return t
    }
    for r in rows { _ = total(r.pid) }
    return memo
}
