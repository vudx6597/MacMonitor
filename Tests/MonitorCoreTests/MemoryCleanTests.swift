import Testing
@testable import MonitorCore

@MainActor @Test func menuPurgeOnly() async {
    var purges = 0
    var result = await MemoryReport.run(purge: true, quitApps: { _, _ in
        Issue.record("The menu must not quit apps")
        return ([], [], [])
    }, stop: { _ in
        Issue.record("The menu must not stop processes")
    }, purgeCache: { purges += 1 })
    #expect(purges == 1)
    result.freeChange = -1024
    #expect(result.status == .success)
    #expect(result.purged)
    #expect(result.quit.isEmpty && result.stopped.isEmpty)
}

@MainActor @Test func cancelledOrFailedPurge() async {
    let cancelled = await MemoryReport.run(purge: true) { throw Cancelled() }
    #expect(cancelled.status == .cancelled)
    #expect(cancelled.title == L("Đã huỷ"))
    #expect(Language.strings["Đã huỷ"]?.count == 4)
    #expect(!cancelled.purged && cancelled.actions.isEmpty)
    #expect(cancelled.freeChange == nil)
    let failed = await MemoryReport.run(purge: true) { throw Failure("denied") }
    #expect(failed.status == .failed)
    #expect(failed.failures == ["denied"])
    #expect(!failed.purged)
}

@MainActor @Test func cancelledPurgeAfterQuitIsPartial() async {
    let app = OpenApp(pid: 999999, name: "Editor", bundle: "/Editor.app", windows: 1,
                      hidden: false, active: false)
    let result = await MemoryReport.run(apps: [app], purge: true, quitApps: { apps, force in
        #expect(apps == [app] && !force)
        return (["Editor"], [], [])
    }, purgeCache: { throw Cancelled() })
    #expect(result.status == .partial)
    #expect(result.quit == ["Editor"])
    #expect(result.cancelled && !result.purged)

    let refused = await MemoryReport.run(apps: [app], purge: false, quitApps: { _, _ in
        ([], [app], [])
    }, purgeCache: { Issue.record("Purge was not selected") })
    #expect(refused.status == .failed)
    #expect(refused.stubborn == [app] && refused.quit.isEmpty)
}

@Test func changedAppCannotQuit() {
    let app = OpenApp(pid: 999999, name: "Editor", bundle: "/Editor.app", windows: 1,
                      hidden: false, active: false, start: 42, executable: "/Editor.app/main")
    #expect(app.matches(start: 42, executable: "/Editor.app/main"))
    #expect(!app.matches(start: 43, executable: "/Editor.app/main"))
    #expect(!app.matches(start: 0, executable: "/Editor.app/main"))
    #expect(!app.matches(start: 42, executable: "/Editor.app/replacement"))
}
