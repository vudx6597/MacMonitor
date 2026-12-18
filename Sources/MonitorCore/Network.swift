import Foundation
import Probe

public func isLocalHost(_ host: String) -> Bool {
    let h = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
    return h.hasPrefix("127.") || h == "::1" || h.hasPrefix("::ffff:127.") || h == "localhost"
}

/// Parses `lsof -FpPn` output into "TCP 8080" / "UDP 1900" per PID, keeping only ports
/// reachable from outside this Mac. Connected sockets, mDNS (5353) and ephemeral UDP
/// ports (≥ 49152, mostly client sockets such as QUIC) are skipped.
public func parseListeners(_ text: String) -> [Int32: Set<String>] {
    var result = [Int32: Set<String>]()
    var pid: Int32?
    var proto = ""
    for line in text.split(separator: "\n") {
        switch line.first {
        case "p": pid = Int32(line.dropFirst())
        case "P": proto = String(line.dropFirst())
        case "n":
            let name = line.dropFirst()
            guard let pid, !name.contains("->"), let colon = name.lastIndex(of: ":"),
                  let port = UInt16(name[name.index(after: colon)...]) else { continue }
            if isLocalHost(String(name[..<colon])) { continue }
            if proto == "UDP" && (port == 5353 || port >= 49152) { continue }
            result[pid, default: []].insert("\(proto) \(port)")
        default: break
        }
    }
    return result
}

/// Nil when lsof could not run; lsof exits with 1 when it simply finds nothing.
package func lsofListeners() -> [Int32: Set<String>]? {
    guard let (status, output) = try? run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-iUDP", "-FpPn"]),
          status == 0 || (status == 1 && output.isEmpty) else { return nil }
    return parseListeners(output)
}

/// Orders "TCP 22" before "TCP 8080" (numeric, not text, order).
func portOrder(_ a: String, _ b: String) -> Bool {
    let x = a.split(separator: " "), y = b.split(separator: " ")
    if x.first != y.first { return a < b }
    return (Int(x.last ?? "") ?? 0) < (Int(y.last ?? "") ?? 0)
}

func filteredListeners(_ rows: some Sequence<SocketRow>) -> [Int32: Set<String>] {
    var result = [Int32: Set<String>]()
    for row in rows where row.isLocal == 0 {
        let udp = row.proto == IPPROTO_UDP
        if udp && (row.port == 5353 || row.port >= 49152) { continue }
        result[row.pid, default: []].insert((udp ? "UDP " : "TCP ") + String(row.port))
    }
    return result
}

public func listeners() -> [Int32: Set<String>]? {
    guard let rows = try? ProcessSamples.shared.rows() else { return lsofListeners() }
    return listeners(rows)
}

package func listeners(_ rows: [Item]) -> [Int32: Set<String>]? {
    nativeListeners(rows) ?? lsofListeners()
}

package func nativeListeners(_ rows: [Item]) -> [Int32: Set<String>]? {
    let pids = rows.lazy.filter(\.mine).map(\.pid)
    let ids = Array(pids)
    var count: Int32 = 0
    guard let buffer = socketRows(ids, Int32(ids.count), &count) else { return nil }
    defer { free(buffer) }
    return filteredListeners(UnsafeBufferPointer(start: buffer, count: Int(count)))
}
