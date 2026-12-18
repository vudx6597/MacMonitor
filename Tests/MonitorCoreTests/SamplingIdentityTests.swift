import Foundation
import Testing
@testable import MonitorCore

private func process(_ pid: Int32 = 4242, start: UInt64 = 1, path: String = "/opt/a") -> Item {
    Item(pid: pid, parent: 1, uid: getuid(), cpu: 1, ram: 2, age: "", path: path, start: start)
}

@Test func rawProcessRowsExpireAfterOneSecond() throws {
    var now = ContinuousClock.now
    var reads = 0
    let samples = ProcessSamples(now: { now }, collect: {
        reads += 1
        return [process(start: UInt64(reads))]
    })
    let first = try samples.rows(refresh: true)
    now += .seconds(1)
    #expect(try samples.rows() == first)
    #expect(reads == 1)
    now += .milliseconds(1)
    #expect(try samples.rows().first?.start == 2)
    #expect(reads == 2)
    now += .milliseconds(100)
    #expect(try samples.rows(refresh: true).first?.start == 3)
    #expect(try samples.rows().first?.start == 3)
    #expect(reads == 3)
}

@Test func rawProcessRowsShareConcurrentReads() async throws {
    let now = ContinuousClock.now
    var reads = 0
    let samples = ProcessSamples(now: { now }, collect: {
        reads += 1
        return [process(start: UInt64(reads))]
    })
    try await withThrowingTaskGroup(of: [Item].self) { group in
        for _ in 0..<10 { group.addTask { try samples.rows() } }
        for try await rows in group { #expect(rows == [process()]) }
    }
    #expect(reads == 1)
}

@Test func cacheDropsReusedPIDChangedPathAndUnknownStart() {
    var cache = ProcessCache()
    var calls = 0
    func sample(_ row: Item, _ second: UInt64) -> Item {
        var rows = [row]
        cache.update(&rows, at: second * 1_000_000_000) { _ in
            .init(cpu: second * 100_000_000, read: second * 10, written: second * 20)
        }
        rows[0].signer = cache.signer(row) { _ in
            calls += 1
            return Signer(team: String(calls))
        }
        rows[0].trashURL = cache.target(row) { _ in URL(fileURLWithPath: "/sample\(second)") }
        return rows[0]
    }

    let first = sample(process(), 1)
    let same = sample(process(), 2)
    #expect(same.signer == first.signer && same.trashURL == first.trashURL)
    #expect(same.disk == 30 && same.cpu == 10)
    let changes = [process(start: 2), process(start: 2, path: "/opt/b"),
                   process(start: 0), process(start: 0), process(start: 2, path: "/opt/b")]
    for (i, row) in changes.enumerated() {
        let item = sample(row, UInt64(i + 3))
        #expect(item.signer?.team == String(i + 2))
        #expect(item.trashURL?.path == "/sample\(i + 3)")
        #expect(item.disk == 0 && item.cpu == row.cpu)
    }
}

@Test func diskCounterDropsResetOnlyThatDirection() {
    var cache = ProcessCache()
    func rates(_ second: UInt64, _ read: UInt64, _ written: UInt64) -> Item {
        var rows = [process()]
        cache.update(&rows, at: second * 1_000_000_000) { _ in
            .init(cpu: 0, read: read, written: written)
        }
        return rows[0]
    }
    #expect(rates(1, 100, 200).disk == 0)
    let readReset = rates(2, 4, 240)
    #expect(readReset.diskRead == 0 && readReset.diskWrite == 40)
    let writeReset = rates(3, 10, 1)
    #expect(writeReset.diskRead == 6 && writeReset.diskWrite == 0)
    let next = rates(4, 15, 11)
    #expect(next.diskRead == 5 && next.diskWrite == 10)
}

@Test func actionRefusesDifferentExecutableOrStart() {
    let item = process()
    #expect(item.matches(start: 1, path: "/opt/a"))
    #expect(!item.matches(start: 1, path: "/opt/b"))
    #expect(!item.matches(start: 2, path: "/opt/a"))
    #expect(!process(start: 0).matches(start: 0, path: "/opt/a"))
}

@Test func trashRequestKeepsScannedFileIdentity() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try Data([1]).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    var item = process(path: file.path)
    item.trashURL = file
    let scanned = try #require(FileStamp(file.path))
    try Data([2, 3]).write(to: file, options: .atomic)
    let request = Request(item, .trash)
    #expect(request.item.trashIdentity == scanned)
    #expect(request.item.trashIdentity?.matches(file.path) == false)
    #expect(request.file == file)
}

@Test func rawProcessRowsIncludeQuietAndNestedHelpers() throws {
    let apps = (0..<50).map { i in
        OpenApp(pid: Int32(i + 100), name: "App\(i)", bundle: i == 0 ? "/A.app" : "/A.app/B\(i).app",
                windows: 0, hidden: false, active: false)
    }
    let rows = (0..<1000).map { i in
        process(Int32(i + 100), path: apps[i % apps.count].bundle + "/helper")
    }
    let samples = ProcessSamples(collect: { rows })
    let grouped = measure(apps, try samples.rows())
    #expect(grouped.count == 50)
    #expect(grouped.allSatisfy { $0.processes == 20 && $0.ram == 40 })
    #expect(grouped.reduce(0) { $0 + $1.ram } == rows.reduce(0) { $0 + $1.ram })
}

@Test func identicalBundlesCountEachHelperOnce() {
    let apps = [Int32(100), 101].map {
        OpenApp(pid: $0, name: "App", bundle: "/A.app", windows: 0, hidden: false, active: false)
    }
    let helper = Item(pid: 102, parent: 101, uid: getuid(), cpu: 0, ram: 9, age: "",
                      path: "/A.app/Helper.app/helper", start: 1)
    let rows = [process(100, path: "/A.app/main"), process(101, path: "/A.app/main"), helper]
    let grouped = measure(apps, rows)
    #expect(grouped.map(\.pid) == [101, 100])
    #expect(grouped.map(\.processes) == [2, 1])
    #expect(grouped.map(\.ram) == [11, 2])
}
