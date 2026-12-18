import Foundation
import IOKit
import Probe

/// Machine-wide usage at one moment. Rates (CPU, disk I/O) are nil on the first sample.
public struct SystemSample: Hashable, Sendable, Identifiable {
    public var time = Date()
    /// Whole machine, 0–100 %.
    public var cpu: Double?
    public var memoryTotal: UInt64 = 0, memoryApp: UInt64 = 0, memoryWired: UInt64 = 0
    public var memoryCompressed: UInt64 = 0, memoryCached: UInt64 = 0
    public var swapTotal: UInt64 = 0, swapUsed: UInt64 = 0
    public var diskTotal: Int64 = 0, diskFree: Int64 = 0
    /// Bytes per second over all disks.
    public var diskRead: Double?, diskWrite: Double?
    public var pressure = Pressure.normal

    public init() {}
    public var id: Date { time }
    public var memoryUsed: UInt64 { memoryApp + memoryWired + memoryCompressed }
    /// Neither used nor holding file cache.
    public var memoryFree: UInt64 { memoryTotal > memoryUsed + memoryCached ? memoryTotal - memoryUsed - memoryCached : 0 }
    public var memoryPercent: Double { memoryTotal == 0 ? 0 : Double(memoryUsed) / Double(memoryTotal) * 100 }
    public var swapPercent: Double { swapTotal == 0 ? 0 : Double(swapUsed) / Double(swapTotal) * 100 }
    public var diskUsed: Int64 { diskTotal - diskFree }
    public var diskPercent: Double { diskTotal == 0 ? 0 : Double(diskUsed) / Double(diskTotal) * 100 }
}

/// Total bytes read and written by all block storage drivers since boot.
func diskBytes() -> (read: UInt64, written: UInt64)? {
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS else { return nil }
    defer { IOObjectRelease(iterator) }
    var read: UInt64 = 0, written: UInt64 = 0
    var service = IOIteratorNext(iterator)
    while service != 0 {
        if let stats = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any] {
            read += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            written += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        IOObjectRelease(service)
        service = IOIteratorNext(iterator)
    }
    return (read, written)
}

/// A reset invalidates just this counter's interval, never the opposite direction.
func diskRate(_ value: UInt64, since previous: UInt64, seconds: Double) -> Double? {
    value >= previous && seconds > 0 ? Double(value - previous) / seconds : nil
}

/// Keeps the previous counters so CPU and disk I/O can be turned into rates.
final class SystemProbe {
    private var ticks: CPUTicks?
    private var disk: (read: UInt64, written: UInt64, at: UInt64)?

    func sample() -> SystemSample {
        var s = memorySample()
        var t = CPUTicks()
        if cpuTicks(&t) == 0 {
            if let p = ticks {
                let busy = Double((t.user &- p.user) &+ (t.system &- p.system) &+ (t.nice &- p.nice))
                let all = busy + Double(t.idle &- p.idle)
                if all > 0 { s.cpu = busy / all * 100 }
            }
            ticks = t
        }
        if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
            s.diskTotal = Int64(v.volumeTotalCapacity ?? 0)
            s.diskFree = v.volumeAvailableCapacityForImportantUsage ?? 0
            if s.diskFree <= 0 { s.diskFree = Int64(v.volumeAvailableCapacity ?? 0) }
        }
        let now = DispatchTime.now().uptimeNanoseconds
        if let d = diskBytes() {
            if let p = disk, now > p.at {
                let seconds = Double(now - p.at) / 1e9
                s.diskRead = diskRate(d.read, since: p.read, seconds: seconds)
                s.diskWrite = diskRate(d.written, since: p.written, seconds: seconds)
            }
            disk = (d.read, d.written, now)
        }
        return s
    }
}
