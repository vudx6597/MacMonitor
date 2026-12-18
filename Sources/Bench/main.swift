// swift run -c release Bench cancel [--files 100000]
import Foundation
import Darwin
import MonitorCore

func measure(_ root: String) async -> Bool {
    async let nodes = DiskNode.children(of: root)
    async let targets = Disk.measureChildren(of: root)
    let (a, b) = await (nodes, targets)
    return !a.isEmpty && b == a.count
}

func seconds(_ duration: Duration) -> Double {
    let c = duration.components
    return Double(c.seconds) + Double(c.attoseconds) / 1e18
}

func run(_ count: Int) async throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer {
        do { try fm.removeItem(at: root) }
        catch { print("Temporary tree cleanup failed") }
    }
    let data = Data([1])
    for i in 0..<count {
        let dir = root.appendingPathComponent(i < 10000 ? "wide" : "group\(i / 10000)/\(i / 500)")
        if i == 0 || (i >= 10000 && i % 500 == 0) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try data.write(to: dir.appendingPathComponent(String(i)))
    }

    guard let resolved = realpath(root.path, nil) else { throw CocoaError(.fileReadUnknown) }
    defer { free(resolved) }
    let path = String(cString: resolved)
    let start = ContinuousClock.now
    let valid = await measure(path)
    var usage = rusage_info_v4()
    let status = withUnsafeMutablePointer(to: &usage) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
        }
    }
    guard status == 0, valid else { throw CocoaError(.fileReadUnknown) }
    print(String(format: "%d files, full %.3f s, process lifetime peak %.2f MiB",
                 count, seconds(start.duration(to: .now)), Double(usage.ri_lifetime_max_phys_footprint) / 1048576))
    var times = [Double]()
    for _ in 0..<20 {
        let task = Task.detached { () -> ContinuousClock.Instant in
            _ = await measure(path)
            return .now
        }
        try await Task.sleep(for: .milliseconds(300))
        let cancel = ContinuousClock.now
        task.cancel()
        let elapsed = seconds(cancel.duration(to: await task.value)) * 1000
        if elapsed >= 0 { times.append(elapsed) }
    }
    times.sort()
    print("Cancelled in flight: \(times.count)/20")
    if times.count == 20 {
        print(String(format: "p50 %.2f ms, p95 %.2f ms (target <500 ms)", (times[9] + times[10]) / 2, times[18]))
    }
}

let args = CommandLine.arguments
if args.count >= 2, args[1] == "cancel",
   args.count == 2 || (args.count == 4 && args[2] == "--files"),
   let count = Int(args.count == 2 ? "100000" : args[3]), count > 0 {
    do { try await run(count) }
    catch { print("Benchmark failed"); exit(1) }
} else {
    print("swift run -c release Bench cancel [--files 100000]")
    exit(1)
}
