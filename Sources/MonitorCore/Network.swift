import Foundation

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
public func listeners() -> [Int32: Set<String>]? {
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
