import Testing
import Foundation
@testable import MonitorCore

private let developer = Signer(developer: true, notarized: true, team: "ABCDE12345", cdhash: "aa")
private let downloads = NSHomeDirectory() + "/Downloads/"

private func row(_ path: String, cpu: Double = 0, ram: Double = 0) -> Item {
    Item(pid: 4242, parent: 1, uid: getuid(), cpu: cpu, ram: ram, age: "01:00", path: path, start: 0)
}

private func check(_ rows: [Item], rules: Rules = Rules(), ports: [Int32: Set<String>] = [:],
                   autostart: [String: String] = [:], signer: Signer? = developer, cwd: String = "/") -> [Item] {
    flagged(rows, rules: rules, ports: ports, autostart: autostart, signer: { _ in signer }, cwd: { _ in cwd })
}

@Test func thresholds() {
    #expect(check([row("/Applications/A", cpu: 24.9, ram: 299)]).isEmpty)
    #expect(check([row("/Applications/A", cpu: 25)]).first?.reasons == [.cpu])
    #expect(check([row("/Applications/A", ram: 300)]).first?.reasons == [.ram])
    #expect(check([row("/Applications/A", cpu: 25, ram: 300)]).first?.severity == .both)
    #expect(check([row("/Applications/A")], rules: Rules(showAll: true)).first?.severity == .normal)
    #expect(check([row("/Applications/A", cpu: 60)], rules: Rules(cpuLimit: 80)).isEmpty)
}

@Test func reapplyRulesToOneSample() {
    let cpu = row("/Applications/A", cpu: 25)
    let server = Item(pid: 4243, parent: 1, uid: getuid(), cpu: 10, ram: 300,
                      age: "01:00", path: "/Applications/B", start: 123)
    var probes = 0
    let items = inspectedItems([cpu, server], ports: [server.pid: ["TCP 8080"]], autostart: [:],
                               signer: { _ in probes += 1; return developer }, cwd: { _ in "/" },
                               checkAlive: false, trash: { _ in nil })
    let system = SystemSample()
    let point = Point(time: system.time, cpu: cpu.cpu, ram: cpu.ram, disk: cpu.disk)
    let raw = RawSample(unfiltered: Scan(items: items, history: [cpu.id: [point]], system: system,
                                         systemHistory: [system], portsAvailable: true))
    for limit in 16...35 {
        let scan = raw.applying(Rules(cpuLimit: limit))
        #expect(scan.items.map(\.pid) == (limit <= 25 ? [cpu.pid, server.pid] : [server.pid]))
        #expect(scan.items.last?.reasons == [.ram, .listening(["TCP 8080"])])
        #expect(scan.history[cpu.id] == [point])
        #expect(scan.systemHistory == [system])
    }
    var rules = Rules(cpuLimit: 26, ramLimit: 301, trusted: ["/Applications/B|ABCDE12345"])
    #expect(raw.applying(rules).items.isEmpty)
    rules.showAll = true
    #expect(raw.applying(rules).items.map(\.trusted) == [false, true])
    rules.cpuLimit = 10
    rules.ramLimit = 300
    #expect(raw.applying(rules).items.last?.reasons == [.cpu, .ram])
    rules.trusted = []
    #expect(raw.applying(rules).items.last?.reasons == [.cpu, .ram, .listening(["TCP 8080"])])
    #expect(probes == 2)
}

@Test func appleAndSystemAreHidden() {
    #expect(check([row("/Applications/A", cpu: 100)], rules: Rules(showAll: true), signer: Signer(apple: true, developer: true)).isEmpty)
    #expect(check([row("/usr/libexec/thing", cpu: 100)], signer: nil).isEmpty)
    #expect(check([row("relative/path", cpu: 100)], signer: nil).isEmpty)
}

@Test func origin() {
    #expect(check([row(downloads + "tool")], signer: nil).first?.reasons == [.unverifiedDownload])
    #expect(check([row(downloads + "tool")]).isEmpty)
    #expect(check([row("/private/tmp/x")]).first?.reasons == [.temporary])
    #expect(check([row("/private/var/folders/ab/cd/T/x")]).first?.reasons == [.temporary])
    #expect(check([row("/Applications/A")], cwd: NSHomeDirectory() + "/.Trash/old").first?.reasons == [.trash])
    #expect(check([row("/Applications/A")], cwd: NSHomeDirectory() + "/.Trash").first?.reasons == [.trash])
}

@Test func autostart() {
    let map = ["/opt/agent": "/Library/LaunchDaemons/x.plist"]
    let r = check([row("/opt/agent")], autostart: map, signer: nil)
    #expect(r.first?.reasons == [.unverifiedAutostart("x.plist")])
    #expect(r.first?.autostart == "/Library/LaunchDaemons/x.plist")
    #expect(check([row("/opt/agent")], autostart: map).isEmpty)
}

@Test func listeningFlag() {
    let r = check([row("/Applications/A")], ports: [4242: ["TCP 8080", "TCP 22"]])
    #expect(r.first?.reasons == [.listening(["TCP 22", "TCP 8080"])])
    #expect(r.first?.severity == .review)
}

@Test func trustKeepsResourceWarningsOnly() {
    let busy = row(downloads + "tool", cpu: 90)
    let key = busy.trustKey // unsigned → path|unsigned
    let r = check([busy], rules: Rules(trusted: [key]), signer: nil)
    #expect(r.first?.reasons == [.cpu])
    #expect(r.first?.trusted == true)
    #expect(check([row(downloads + "tool")], rules: Rules(trusted: [key]), signer: nil).isEmpty)
}

@Test func trustKeyFollowsDeveloperOrBinary() {
    var i = row("/Applications/A")
    i.signer = developer
    #expect(i.trustKey == "/Applications/A|ABCDE12345")
    i.signer = Signer(team: "ABCDE12345", cdhash: "ff") // team present but signature not valid
    #expect(i.trustKey == "/Applications/A|ff")
}

@Test func listenerParsing() {
    let text = """
    p10
    f3
    PTCP
    n*:8080
    f4
    PTCP
    n127.0.0.1:9000
    f5
    PTCP
    n[::1]:9001
    f6
    PTCP
    n[::ffff:127.0.0.1]:9002
    f7
    PUDP
    n*:5353
    f8
    PUDP
    n*:61000
    f9
    PUDP
    n*:1900
    f10
    PUDP
    n*:*
    p11
    f3
    PTCP
    n192.168.1.2:22
    f4
    PTCP
    n10.0.0.1:5000->10.0.0.2:443
    """
    let r = parseListeners(text)
    #expect(r[10] == ["TCP 8080", "UDP 1900"])
    #expect(r[11] == ["TCP 22"])
    #expect(isLocalHost("[::ffff:127.0.0.1]"))
    #expect(!isLocalHost("192.168.1.2"))
}

@Test func psParsing() {
    let i = parseProcessLine("  123     1   501  12.5  20480 01:02:03 /Applications/My App.app/Contents/MacOS/My App")
    #expect(i?.pid == 123)
    #expect(i?.parent == 1)
    #expect(i?.cpu == 12.5)
    #expect(i?.ram == 20)
    #expect(i?.age == "01:02:03")
    #expect(i?.path == "/Applications/My App.app/Contents/MacOS/My App")
    #expect(parseProcessLine("garbage") == nil)
}

@Test func protectedProcesses() {
    var i = row("/System/Library/thing")
    i.start = 1
    #expect(!i.controllable)
    i = Item(pid: 1, parent: 0, uid: getuid(), cpu: 0, ram: 0, age: "", path: "/Applications/A", start: 1)
    #expect(!i.controllable)
    i = row(downloads + "python3.12")
    i.start = 1
    #expect(i.controllable)
    #expect(i.resolveTrashTarget() == nil) // shared interpreters are never deleted
}

@Test func severity() {
    #expect(Severity([]) == .normal)
    #expect(Severity([.ram]) == .ram)
    #expect(Severity([.cpu, .temporary]) == .review)
}

@Test func csvEscaping() {
    var i = row("/Applications/a,\"b\"", cpu: 1.26)
    i.reasons = [.cpu, .ram]
    let lines = exportCSV([i]).split(separator: "\n")
    #expect(lines.count == 2)
    #expect(lines[1].contains("\"/Applications/a,\"\"b\"\"\""))
    #expect(lines[1].contains(",1.3,"))
    #expect(lines[1].contains(L("CPU cao") + "; " + L("RAM cao")))
}

@Test func systemSample() {
    let probe = SystemProbe()
    let first = probe.sample()
    #expect(first.cpu == nil)
    #expect(first.memoryTotal > 0)
    #expect(first.memoryUsed <= first.memoryTotal)
    #expect(first.diskTotal > 0 && first.diskFree > 0)
    Thread.sleep(forTimeInterval: 0.3)
    let second = probe.sample()
    #expect(second.cpu.map { (0...100).contains($0) } == true)
    #expect(second.diskRead != nil)
}

@Test func everyStringIsTranslated() throws {
    #expect(Language.strings.values.allSatisfy { $0.count == Language.codes.count && !$0.contains("") })
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let literal = try NSRegularExpression(pattern: #"L\("((?:[^"\\]|\\.)*)"\)"#)
    var count = 0
    for dir in ["Sources/MonitorCore", "Sources/BoltScope"] {
        let folder = root.appendingPathComponent(dir)
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".swift") && name != "Language.swift" {
            let text = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
            for m in literal.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let key = (text as NSString).substring(with: m.range(at: 1))
                #expect(Language.strings[key] != nil, "missing translation in \(name): \(key)")
                count += 1
            }
        }
    }
    #expect(count > 50)
    // Format strings keep the same placeholders in every language.
    for row in Language.strings.values {
        let holes = row.map { s in ["%@", "%d", "%%"].map { s.components(separatedBy: $0).count } }
        #expect(Set(holes).count == 1, "placeholders differ: \(row[0])")
    }
}

@Test func groupTotalsIncludeAllDescendants() {
    func p(_ pid: Int32, _ parent: Int32, _ cpu: Double, _ ram: Double) -> Item {
        var i = Item(pid: pid, parent: parent, uid: 0, cpu: cpu, ram: ram, age: "", path: "/x", start: 1)
        i.diskRead = 10; i.diskWrite = 5
        return i
    }
    // 10 → 11 → 12, 10 → 13; 20 alone; 30 ↔ 31 is a broken cycle.
    let t = groupTotals([p(10, 1, 5, 100), p(11, 10, 2, 50), p(12, 11, 1, 25), p(13, 10, 3, 10),
                         p(20, 1, 7, 70), p(30, 31, 1, 1), p(31, 30, 1, 1)])
    #expect(t[10] == Totals(cpu: 11, ram: 185, diskRead: 40, diskWrite: 20, count: 3))
    #expect(t[11] == Totals(cpu: 3, ram: 75, diskRead: 20, diskWrite: 10, count: 1))
    #expect(t[20]?.count == 0)
    #expect(t[30] != nil && t[31] != nil)
}

@Test func ancestorChain() {
    let parents: [Int32: Int32] = [50: 40, 40: 30, 30: 1, 1: 0, 7: 8, 8: 7]
    #expect(ancestors(of: 50, parents: parents) == [40, 30, 1])
    #expect(ancestors(of: 7, parents: parents) == [8]) // cycle stops
    #expect(ancestors(of: 99, parents: parents).isEmpty)
}

@Test func bundleAlertsUseOwnValuesAndKeepPIDFindings() {
    func member(_ pid: Int32, _ name: String, _ ram: Double) -> Item {
        Item(pid: pid, parent: pid == 41001 ? 1 : 41001, uid: getuid(), cpu: 10, ram: ram,
             age: "", path: "/A.app/Contents/" + name, start: 0)
    }
    var main = member(41001, "MacOS/A", 100)
    main.group = Totals(cpu: 100, ram: 900)
    let rows = [member(41002, "Helpers/H", 120), main, member(41003, "Helpers/G", 120),
                member(41004, "Nested.app/Contents/MacOS/N", 200)]
    #expect(check(rows).isEmpty)
    let rules = Rules(perApp: true)
    let warnings = check(rows, rules: rules)
    #expect(warnings.map(\.pid) == [41001])
    #expect(warnings.first?.appAlert?.ram == 340)
    #expect(warnings.first?.appAlert?.cpu == 30)
    #expect(warnings.first?.appAlert?.processes.count == 3)
    #expect(warnings.first?.ram == 100)
    #expect(warnings.first?.severity == .both)
    let network = check(rows, rules: rules, ports: [41002: ["TCP 80"]])
    #expect(network.first { $0.pid == 41002 }?.reasons == [.listening(["TCP 80"])])
}
