import Foundation

/// Thrown by `firstOf(timeout:onTimeout:_:)` when the deadline wins.
struct DeadlinePassed: Error {}

/// `operation`, or `DeadlinePassed` once `timeout` seconds pass, whichever is
/// first. `onTimeout` runs only when the deadline wins, for callers whose work
/// has a cancel of its own (an `MKLocalSearch`).
///
/// Not a task group. A group waits for every child before it returns, even
/// after `cancelAll()`, so a call that ignores cancellation would hold the
/// timeout hostage for as long as it hangs. Here one continuation is resumed by
/// whichever of two tasks finishes first; the other is cancelled and never
/// waited for. Cancelling the caller resumes it at once too.
///
/// TWIN FILE: ios/SimplePhoneWidget/Deadline.swift and
/// modules/launcher-native/ios/Deadline.swift are byte-identical, because the
/// widget and the module are separate binaries that cannot share a file;
/// release.test.ts compares them. Foundation only, so `./scripts/test-weather`
/// runs it.
func firstOf<T>(
    timeout: TimeInterval,
    onTimeout: @escaping @Sendable () -> Void = {},
    _ operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    let race = Race<T>()
    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { continuation in
            race.run(continuation, timeout: timeout, onTimeout: onTimeout, operation)
        }
    } onCancel: {
        race.finish(.failure(CancellationError()))
    }
}

/// One continuation, resumed exactly once, and the two tasks racing for it.
private final class Race<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?
    private var tasks: [Task<Void, Never>] = []
    private var finished = false

    func run(
        _ continuation: CheckedContinuation<T, Error>,
        timeout: TimeInterval,
        onTimeout: @escaping @Sendable () -> Void,
        _ operation: @escaping @Sendable () async throws -> T
    ) {
        // The caller may have been cancelled before the race began.
        let cancelledEarly = lock.withLock { () -> Bool in
            if finished { return true }
            self.continuation = continuation
            return false
        }
        if cancelledEarly {
            continuation.resume(throwing: CancellationError())
            return
        }

        let work = Task {
            do {
                let value = try await operation()
                self.finish(.success(value))
            } catch {
                self.finish(.failure(error))
            }
        }
        let timer = Task {
            try? await Task.sleep(nanoseconds: UInt64(max(0, timeout) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            if self.finish(.failure(DeadlinePassed())) { onTimeout() }
        }

        // Either task may already have finished the race; then nothing is
        // left to keep, and the other one is cancelled here instead.
        let late = lock.withLock { () -> Bool in
            if finished { return true }
            tasks = [work, timer]
            return false
        }
        if late {
            work.cancel()
            timer.cancel()
        }
    }

    /// Resumes the continuation if nothing has yet, cancels both tasks, and
    /// says whether this call was the one that finished the race.
    @discardableResult
    func finish(_ result: Result<T, Error>) -> Bool {
        let claimed = lock.withLock { () -> (CheckedContinuation<T, Error>?, [Task<Void, Never>])? in
            if finished { return nil }
            finished = true
            defer {
                continuation = nil
                tasks = []
            }
            return (continuation, tasks)
        }
        guard let (continuation, tasks) = claimed else { return false }
        tasks.forEach { $0.cancel() }
        continuation?.resume(with: result)
        return true
    }
}
