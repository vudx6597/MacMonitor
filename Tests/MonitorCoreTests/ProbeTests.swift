import Foundation
import Testing
import Probe
@testable import MonitorCore

@Test func elapsedFormats() {
    #expect(elapsedTime(0) == "00:00")
    #expect(elapsedTime(3599) == "59:59")
    #expect(elapsedTime(3600) == "01:00:00")
    #expect(elapsedTime(86400 + 62) == "1-00:01:02")
}

@Test func otherUsageExpiry() {
    var time = ContinuousClock.now, calls = 0
    let other = Item(pid: 44, parent: 1, uid: getuid() ^ 1, cpu: 4, ram: 12, age: "", path: "/a", start: 1)
    let cache = OtherUsage(now: { time }, collect: { calls += 1; return [other] })
    var rows = [Item]()
    cache.apply(&rows)
    #expect(calls == 0)
    rows = [other]
    cache.apply(&rows)
    time += .seconds(59)
    rows[0].cpu = 0
    cache.apply(&rows)
    #expect(calls == 1 && rows[0].cpu == 4)
    rows[0].path = "/b"
    cache.apply(&rows)
    #expect(rows[0].ram == 0)
    time += .seconds(1)
    rows = [other]
    cache.apply(&rows)
    #expect(calls == 2 && rows[0].ram == 12)
    rows = []
    cache.apply(&rows)
    rows = [other]
    cache.apply(&rows)
    #expect(rows[0].cpu == 0)
}

@Test func socketFilters() {
    func socket(_ port: UInt16, udp: Bool = true, local: Bool = false) -> SocketRow {
        SocketRow(pid: 12, port: port, proto: UInt8(udp ? IPPROTO_UDP : IPPROTO_TCP), isLocal: local ? 1 : 0)
    }
    let rows = [socket(5353), socket(49152), socket(49151), socket(22, local: true),
                socket(5353, udp: false), socket(60000, udp: false), socket(49151)]
    #expect(filteredListeners(rows) == [12: ["UDP 49151", "TCP 5353", "TCP 60000"]])
}
