import Testing
import MonitorCore

@MainActor @Test func staleCompletionCannotClearReplacement() {
    let latest = Latest()
    let old = latest.begin()
    let replacement = latest.begin()
    #expect(!latest.current(old))
    #expect(!latest.finish(old))
    #expect(latest.current(replacement))
    #expect(latest.finish(replacement))
    #expect(!latest.current(replacement))
}
