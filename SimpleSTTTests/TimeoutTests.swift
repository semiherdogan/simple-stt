import Synchronization
import Testing
@testable import SimpleSTT

@Suite(.timeLimit(.minutes(1)))
struct TimeoutTests {
    private struct OperationError: Error, Equatable {}

    private static let limit: Duration = .seconds(60)
    private static let value = 42

    // Never elapses; returns only through cancellation, so no real time passes.
    private static let neverElapses: TimeoutSleep = { _ in
        let (pending, continuation) = AsyncStream<Never>.makeStream()
        for await _ in pending {}
        continuation.finish()
        throw CancellationError()
    }

    private static let elapsesImmediately: TimeoutSleep = { _ in }

    // Blocks until opened and ignores cancellation, like a stalled framework call.
    private final class Gate: Sendable {
        private struct State {
            var isOpen = false
            var waiter: CheckedContinuation<Void, Never>?
        }

        private let state = Mutex(State())

        func wait() async {
            await withCheckedContinuation { continuation in
                let isOpen = state.withLock { state -> Bool in
                    if !state.isOpen { state.waiter = continuation }
                    return state.isOpen
                }
                if isOpen { continuation.resume() }
            }
        }

        func open() {
            let waiter = state.withLock { state -> CheckedContinuation<Void, Never>? in
                state.isOpen = true
                defer { state.waiter = nil }
                return state.waiter
            }
            waiter?.resume()
        }
    }

    @Test func returnsValueWhenOperationFinishesFirst() async throws {
        let result = try await withTimeout(Self.limit, sleep: Self.neverElapses) { Self.value }
        #expect(result == Self.value)
    }

    @Test func throwsTimeoutWithoutWaitingForOperationThatIgnoresCancellation() async {
        let gate = Gate()
        defer { gate.open() }

        await #expect(throws: TimeoutError.self) {
            try await withTimeout(Self.limit, sleep: Self.elapsesImmediately) {
                await gate.wait()
                return Self.value
            }
        }
    }

    @Test func callerCancellationThrowsCancellationError() async {
        let gate = Gate()
        defer { gate.open() }

        let task = Task {
            try await withTimeout(Self.limit, sleep: Self.neverElapses) {
                await gate.wait()
                return Self.value
            }
        }
        task.cancel()

        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func callerCancellationMidFlightThrowsCancellationError() async {
        let started = Gate()
        let gate = Gate()
        defer { gate.open() }

        let task = Task {
            try await withTimeout(Self.limit, sleep: Self.neverElapses) {
                started.open()
                await gate.wait()
                return Self.value
            }
        }
        await started.wait()
        task.cancel()

        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func operationFinishingFirstCancelsTimerTask() async throws {
        let sleepCancelled = Mutex(false)
        let sleepStarted = Gate()
        let sleepEnded = Gate()

        let sleep: TimeoutSleep = { _ in
            let (stream, continuation) = AsyncStream<Never>.makeStream()
            sleepStarted.open()
            await withTaskCancellationHandler {
                for await _ in stream {}
            } onCancel: {
                sleepCancelled.withLock { $0 = true }
                continuation.finish()
            }
            sleepEnded.open()
            throw CancellationError()
        }

        let result = try await withTimeout(Self.limit, sleep: sleep) {
            await sleepStarted.wait()
            return Self.value
        }

        #expect(result == Self.value)
        await sleepEnded.wait()
        #expect(sleepCancelled.withLock { $0 })
    }

    @Test func raceFinishFailureThenSuccessDeliversFailure() async {
        let race = TimeoutRace<Int>()
        await #expect(throws: OperationError()) {
            try await withCheckedThrowingContinuation { continuation in
                #expect(race.install(continuation))
                race.finish(.failure(OperationError()))
                race.finish(.success(Self.value))
            }
        }
    }

    @Test func raceFinishSuccessThenFailureDeliversSuccess() async throws {
        let race = TimeoutRace<Int>()
        let result = try await withCheckedThrowingContinuation { continuation in
            #expect(race.install(continuation))
            race.finish(.success(Self.value))
            race.finish(.failure(OperationError()))
        }
        #expect(result == Self.value)
    }

    @Test func raceFinishBeforeInstallReturnsFalseAndResumesWithOutcome() async throws {
        let race = TimeoutRace<Int>()
        race.finish(.success(Self.value))
        let result = try await withCheckedThrowingContinuation { continuation in
            #expect(!race.install(continuation))
        }
        #expect(result == Self.value)
    }

    @Test func raceCancelsTrackedTasksOnFinishAndAfterEnd() async {
        let race = TimeoutRace<Int>()
        let beforeTask = Task {
            let (stream, continuation) = AsyncStream<Never>.makeStream()
            await withTaskCancellationHandler {
                for await _ in stream {}
            } onCancel: {
                continuation.finish()
            }
        }
        race.track(beforeTask)
        race.finish(.success(Self.value))
        await beforeTask.value
        #expect(beforeTask.isCancelled)

        let afterTask = Task {
            let (stream, continuation) = AsyncStream<Never>.makeStream()
            await withTaskCancellationHandler {
                for await _ in stream {}
            } onCancel: {
                continuation.finish()
            }
        }
        race.track(afterTask)
        await afterTask.value
        #expect(afterTask.isCancelled)
    }

    @Test func operationErrorPropagates() async {
        await #expect(throws: OperationError()) {
            try await withTimeout(Self.limit, sleep: Self.neverElapses) { () async throws -> Int in
                throw OperationError()
            }
        }
    }
}
