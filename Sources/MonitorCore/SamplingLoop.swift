/// Only the timer is cancellable. A collector that has started keeps its slot until it returns.
@MainActor package final class SamplingLoop {
    private let collect: @MainActor () async throws -> RawSample
    private let receive: (Result<RawSample, Error>) -> Void
    private let now: () -> ContinuousClock.Instant
    private var timer: Task<Void, Never>?
    private(set) var deadline: ContinuousClock.Instant?
    private(set) var worker: Task<Void, Never>?
    private var generation = 0
    private var pending: Int?
    private var lastStart: ContinuousClock.Instant?
    private var lastSuccess: ContinuousClock.Instant?

    package var dashboardVisible = false {
        didSet { if oldValue != dashboardVisible { schedule(revealing: dashboardVisible) } }
    }

    package var paused = false {
        didSet {
            guard oldValue != paused else { return }
            if paused {
                cancelTimer()
                generation += 1
                pending = nil
            } else {
                refresh()
            }
        }
    }

    package init(now: @escaping () -> ContinuousClock.Instant = { .now },
                 collect: @escaping @MainActor () async throws -> RawSample,
                 receive: @escaping (Result<RawSample, Error>) -> Void) {
        self.now = now
        self.collect = collect
        self.receive = receive
    }

    deinit { timer?.cancel() }

    /// A manual refresh is also allowed while paused. Only the newest request waits.
    package func refresh() {
        cancelTimer()
        generation += 1
        pending = generation
        guard worker == nil else { return }
        worker = Task { [weak self] in
            guard let self else { return }
            while let id = pending {
                pending = nil
                lastStart = now()
                let result: Result<RawSample, Error>
                do { result = .success(try await collect()) }
                catch { result = .failure(error) }
                guard id == generation else { continue }
                if case .success = result { lastSuccess = lastStart }
                receive(result)
            }
            worker = nil
            schedule()
        }
    }

    private func cancelTimer() {
        timer?.cancel()
        timer = nil
        deadline = nil
    }

    // Anchor both rates to the same scan, so visibility changes cannot postpone a tick forever.
    private func schedule(revealing: Bool = false) {
        cancelTimer()
        guard !paused, worker == nil, let lastStart else { return }
        // A failed background attempt doesn't make the displayed data fresh.
        let base = revealing ? lastSuccess ?? lastStart : lastStart
        let due = base + .seconds(dashboardVisible ? 5 : 15)
        guard due > now() else { refresh(); return }
        deadline = due
        timer = Task { [weak self] in
            try? await Task.sleep(until: due, tolerance: .zero, clock: .continuous)
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }
}
