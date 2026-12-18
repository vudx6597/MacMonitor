// swift Tools/bench.swift cpu /path/to/BoltScope.app [--runs 3] [--minutes 5]
// swift Tools/bench.swift soak /path/to/BoltScope.app --hours 8 --out "$TMPDIR/bolt.csv"
// swift run -c release Bench cancel [--files 100000]
// Menu interaction requires manual measurement. Use a new CSV in a scratch directory.
import AppKit
import Foundation
import Darwin

struct Failure: Error {
    let reason: String
    init(_ reason: String) { self.reason = reason }
}

func wait(_ seconds: Double) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
}

func median(_ values: [Double]) -> Double {
    let a = values.sorted()
    return (a[(a.count - 1) / 2] + a[a.count / 2]) / 2
}

func usage(_ app: NSRunningApplication) throws -> rusage_info_v4 {
    var info = rusage_info_v4()
    guard !app.isTerminated, withUnsafeMutablePointer(to: &info, {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(app.processIdentifier, RUSAGE_INFO_V4, $0)
        }
    }) == 0, !app.isTerminated else { throw Failure("Process unavailable") }
    return info
}

func withApp(_ url: URL, body: (NSRunningApplication) throws -> Void) throws {
    let workspace = NSWorkspace.shared
    let previous = Set(workspace.runningApplications.map(\.processIdentifier))
    let launch = Process()
    launch.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    launch.arguments = ["-n", url.path]
    launch.standardError = FileHandle.nullDevice
    launch.standardOutput = FileHandle.nullDevice
    try launch.run()
    launch.waitUntilExit()
    guard launch.terminationStatus == 0 else { throw Failure("Launch failed") }
    for _ in 0..<100 {
        wait(0.2)
        let matches = workspace.runningApplications.filter {
            !previous.contains($0.processIdentifier) && $0.bundleURL?.resolvingSymlinksInPath().path == url.path
        }
        guard matches.count <= 1 else { throw Failure("Ambiguous launch") }
        if let app = matches.first {
            defer {
                if !app.isTerminated {
                    _ = app.terminate()
                    for _ in 0..<50 where !app.isTerminated { wait(0.1) }
                    if !app.isTerminated { print("App did not quit") }
                }
            }
            try body(app)
            return
        }
    }
    throw Failure("New app instance unavailable")
}

func footprint(_ r: rusage_info_v4) -> Double { Double(r.ri_phys_footprint) / 1048576 }

func measure(_ app: NSRunningApplication, hidden: Bool, minutes: Int) throws -> [Double] {
    var scale = mach_timebase_info_data_t()
    mach_timebase_info(&scale)
    func ticks(_ r: rusage_info_v4) -> UInt64 {
        r.ri_user_time + r.ri_system_time + r.ri_child_user_time + r.ri_child_system_time
    }
    let start = DispatchTime.now().uptimeNanoseconds
    let first = try usage(app)
    var last = first
    var samples = [footprint(first)]
    guard app.isHidden == hidden else { throw Failure("Unexpected initial visibility") }
    for _ in 0..<(minutes * 12) {
        wait(5)
        guard app.isHidden == hidden else { throw Failure("Visibility changed") }
        last = try usage(app)
        samples.append(footprint(last))
    }
    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
    let cpu = Double(ticks(last) - ticks(first)) * Double(scale.numer) / Double(scale.denom) / 1e9
    return [100 * cpu / elapsed, median(samples), samples.max()!,
            Double(last.ri_pkg_idle_wkups - first.ri_pkg_idle_wkups) / elapsed,
            Double(last.ri_interrupt_wkups - first.ri_interrupt_wkups) / elapsed]
}

func table(_ label: String, _ rows: [[Double]]) {
    print(label, "   CPU%    median MiB    max MiB    pkg/s    interrupt/s")
    for (name, row) in zip(["visible", "hidden "], rows) {
        print(name, row.map { String(format: "%10.3f", $0) }.joined())
    }
}

func soak(_ app: NSRunningApplication, hours: Int, file: FileHandle) throws {
    try file.write(contentsOf: Data("elapsed_seconds,footprint_MiB\n".utf8))
    var samples = [Double]()
    let start = Date()
    for minute in 1...(hours * 60) {
        let remaining = Double(minute * 60) + start.timeIntervalSinceNow
        guard remaining > 0 else { throw Failure("Missed sample interval, keeping partial CSV") }
        wait(remaining)
        let value = footprint(try usage(app))
        try file.write(contentsOf: Data("\(-start.timeIntervalSinceNow),\(value)\n".utf8))
        if minute > 2 { samples.append(value) }
    }
    let first = median(Array(samples.prefix(15))), last = median(Array(samples.suffix(15)))
    print(String(format: "First %.2f MiB, last %.2f MiB, delta %+.2f MiB (target <=5)", first, last, last - first))
}

func run() throws {
    let args = CommandLine.arguments
    guard args.count >= 3, ["cpu", "soak"].contains(args[1]), args.count % 2 == 1 else {
        throw Failure("See usage at top of Tools/bench.swift")
    }
    let url = URL(fileURLWithPath: args[2]).resolvingSymlinksInPath()
    guard url.pathExtension == "app", Bundle(url: url)?.executableURL != nil else { throw Failure("Invalid bundle") }
    var options = [String: String]()
    for i in stride(from: 3, to: args.count, by: 2) { options[args[i]] = args[i+1] }
    var model = [CChar](repeating: 0, count: 256)
    var size = model.count
    sysctlbyname("hw.model", &model, &size, nil, 0)
    let host = ProcessInfo.processInfo
    let capacity = max(1024, Int(proc_listallpids(nil, 0)) + 128)
    var pids = [pid_t](repeating: 0, count: capacity)
    let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
    print(String(cString: model), host.physicalMemory >> 30, "GiB", host.operatingSystemVersionString,
          "processes", count)
    if args[1] == "cpu" {
        guard Set(options.keys).isSubset(of: ["--runs", "--minutes"]),
              let runs = Int(options["--runs"] ?? "3"), runs > 0,
              let minutes = Int(options["--minutes"] ?? "5"), minutes > 0 else { throw Failure("Invalid CPU options") }
        var results = [[[Double]]]()
        for i in 1...runs {
            try withApp(url) { app in
                wait(30)
                let visible = try measure(app, hidden: false, minutes: minutes)
                // hide() often returns false although the app hides a moment later.
                _ = app.hide()
                for _ in 0..<30 where !app.isHidden { wait(0.1) }
                guard app.isHidden else { throw Failure("Hide failed") }
                wait(15)
                let hidden = try measure(app, hidden: true, minutes: minutes)
                results.append([visible, hidden])
                table("Run \(i)", [visible, hidden])
            }
        }
        table("Median", (0..<2).map { state in
            (0..<5).map { column in median(results.map { $0[state][column] }) }
        })
    } else {
        guard Set(options.keys).isSubset(of: ["--hours", "--out"]),
              let hours = Int(options["--hours"] ?? "8"), hours > 0,
              let path = options["--out"] else { throw Failure("Specify --out for a new scratch CSV") }
        let fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Failure("Cannot create new CSV") }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        try withApp(url) { try soak($0, hours: hours, file: file) }
    }
}

do { try run() }
catch let error as Failure { print(error.reason); exit(1) }
catch { print("Benchmark failed"); exit(1) }
