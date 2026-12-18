/// Keep queued callbacks from publishing after replacement or completion.
@MainActor package final class Latest {
    private var generation = 0

    package init() {}

    package func begin() -> Int {
        generation += 1
        return generation
    }

    package func current(_ id: Int) -> Bool { id == generation }

    package func finish(_ id: Int) -> Bool {
        guard current(id) else { return false }
        generation += 1
        return true
    }
}
