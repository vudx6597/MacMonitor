import Testing
@testable import MonitorCore

private func sample() -> RawSample {
    RawSample(unfiltered: Scan(items: [], history: [:], system: SystemSample(),
                               systemHistory: [], portsAvailable: true))
}

@MainActor @Test func coalescesRefreshesAndDropsStaleError() async {
    let started = AsyncStream<Void>.makeStream()
    let release = AsyncStream<Void>.makeStream()
    var scans = 0, results = 0
    let loop = SamplingLoop(collect: {
        scans += 1
        if scans == 1 {
            started.continuation.yield()
            for await _ in release.stream { break }
            throw Failure("stale")
        }
        return sample()
    }, receive: { result in
        if case .failure = result { Issue.record("Superseded error was published") }
        results += 1
    })

    loop.refresh()
    for await _ in started.stream { break }
    for _ in 0..<20 { loop.refresh() }
    #expect(scans == 1)
    release.continuation.finish()
    await loop.worker?.value
    #expect(scans == 2)
    #expect(results == 1)
}

@MainActor @Test func visibilityUsesFixedDeadlines() async {
    let start = ContinuousClock.now
    var now = start
    var scans = 0
    let loop = SamplingLoop(now: { now }, collect: {
        scans += 1
        return sample()
    }, receive: { _ in })
    loop.refresh()
    await loop.worker?.value
    for second in 1...4 {
        now = start + .seconds(second)
        loop.dashboardVisible = true
        #expect(loop.deadline == start + .seconds(5))
        loop.dashboardVisible = false
        #expect(loop.deadline == start + .seconds(15))
    }
    #expect(scans == 1)
    now = start + .seconds(9)
    loop.dashboardVisible = true
    await loop.worker?.value
    #expect(scans == 2)
    #expect(loop.deadline == now + .seconds(5))
}

@MainActor @Test func failedBackgroundScanDoesNotMakeDataFresh() async {
    var now = ContinuousClock.now
    var scans = 0
    let loop = SamplingLoop(now: { now }, collect: {
        scans += 1
        if scans == 2 { throw Failure("unavailable") }
        return sample()
    }, receive: { _ in })
    loop.refresh()
    await loop.worker?.value
    now += .seconds(15)
    loop.refresh()
    await loop.worker?.value
    #expect(loop.deadline == now + .seconds(15))
    now += .seconds(1)
    loop.dashboardVisible = true
    await loop.worker?.value
    #expect(scans == 3)
}

@MainActor @Test func pauseAllowsOnlyManualRefresh() async {
    var now = ContinuousClock.now
    var scans = 0
    let loop = SamplingLoop(now: { now }, collect: {
        scans += 1
        return sample()
    }, receive: { _ in })
    loop.refresh()
    await loop.worker?.value
    loop.paused = true
    now += .seconds(60)
    loop.dashboardVisible = true
    #expect(loop.deadline == nil)
    #expect(loop.worker == nil)
    loop.refresh()
    await loop.worker?.value
    #expect(scans == 2)
    #expect(loop.paused)
    #expect(loop.deadline == nil)
}

@MainActor @Test func lateTimerRevealAndWakeShareOneWorker() async {
    // The first deadline is in the future for the fake clock but already past for Task.sleep.
    var now = ContinuousClock.now - .seconds(60)
    let started = AsyncStream<Void>.makeStream()
    let release = AsyncStream<Void>.makeStream()
    var scans = 0, active = 0, peak = 0
    let loop = SamplingLoop(now: { now }, collect: {
        scans += 1
        active += 1
        peak = max(peak, active)
        defer { active -= 1 }
        if scans == 2 {
            started.continuation.yield()
            for await _ in release.stream { break }
        }
        return sample()
    }, receive: { _ in })
    loop.refresh()
    await loop.worker?.value
    now = .now
    for await _ in started.stream { break }
    loop.dashboardVisible = true
    loop.refresh()
    loop.refresh()
    release.continuation.finish()
    await loop.worker?.value
    #expect(peak == 1)
    #expect(scans == 3)
    loop.paused = true
}
