import Synchronization

struct TimeoutError: Error, Equatable {}

typealias TimeoutSleep = @Sendable (Duration) async throws -> Void

// A task group would wait for its children, so an operation that ignores cancellation is abandoned instead.
func withTimeout<T: Sendable>(
    _ limit: Duration,
    sleep: @escaping TimeoutSleep = { try await Task.sleep(for: $0) },
    operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    let race = TimeoutRace<T>()
    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { continuation in
            guard race.install(continuation) else { return }
            race.track(Task {
                do {
                    race.finish(.success(try await operation()))
                } catch {
                    race.finish(.failure(error))
                }
            })
            race.track(Task {
                do {
                    try await sleep(limit)
                } catch {
                    return
                }
                race.finish(.failure(TimeoutError()))
            })
        }
    } onCancel: {
        race.finish(.failure(CancellationError()))
    }
}

final class TimeoutRace<T: Sendable>: Sendable {
    private struct State {
        var continuation: CheckedContinuation<T, any Error>?
        var outcome: Result<T, any Error>?
        var tasks: [Task<Void, Never>] = []
    }

    private let state = Mutex(State())

    // False when the race already ended, e.g. the caller was cancelled before the continuation existed.
    func install(_ continuation: CheckedContinuation<T, any Error>) -> Bool {
        let outcome = state.withLock { state -> Result<T, any Error>? in
            if state.outcome == nil { state.continuation = continuation }
            return state.outcome
        }
        guard let outcome else { return true }
        continuation.resume(with: outcome)
        return false
    }

    func track(_ task: Task<Void, Never>) {
        let ended = state.withLock { state -> Bool in
            guard state.outcome == nil else { return true }
            state.tasks.append(task)
            return false
        }
        if ended { task.cancel() }
    }

    func finish(_ result: Result<T, any Error>) {
        let pending = state.withLock { state -> (CheckedContinuation<T, any Error>?, [Task<Void, Never>])? in
            guard state.outcome == nil else { return nil }
            state.outcome = result
            let pending = (state.continuation, state.tasks)
            state.continuation = nil
            state.tasks = []
            return pending
        }
        guard let (continuation, tasks) = pending else { return }
        tasks.forEach { $0.cancel() }
        continuation?.resume(with: result)
    }
}
