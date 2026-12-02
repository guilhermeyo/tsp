import Foundation
import os

/// Thrown by `firstOf(timeout:_:)` when the deadline wins.
struct DeadlinePassed: Error {}

/// `operation`, or `DeadlinePassed` once `timeout` seconds pass, whichever is
/// first. `onTimeout` runs when the deadline wins, for the callers whose work
/// has a cancel of its own (an `MKLocalSearch`).
///
/// Not a task group. A group waits for every child before it returns, even
/// after `cancelAll()`, so a call that ignores cancellation would hold the
/// timeout hostage for as long as it hangs. Here the loser is cancelled and
/// simply never heard from again. The widget has its own copy of this in
/// WeatherFetcher.swift: it is a separate binary and cannot see this pod.
func firstOf<T>(
  timeout: TimeInterval,
  onTimeout: @escaping @Sendable () -> Void = {},
  _ operation: @escaping @Sendable () async throws -> T
) async throws -> T {
  let gate = OSAllocatedUnfairLock(initialState: false)
  let claim = { gate.withLock { done in defer { done = true }; return !done } }

  return try await withCheckedThrowingContinuation { continuation in
    let work = Task {
      do {
        let value = try await operation()
        if claim() { continuation.resume(returning: value) }
      } catch {
        if claim() { continuation.resume(throwing: error) }
      }
    }
    Task {
      try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
      if claim() {
        work.cancel()
        onTimeout()
        continuation.resume(throwing: DeadlinePassed())
      }
    }
  }
}

/// Plain values to a JSON string, the only shape that crosses into JS here.
/// See `writeConfigJSON` for why the boundary is stringly typed.
func jsonString<T: Encodable>(_ value: T) -> String {
  guard let data = try? JSONEncoder().encode(value) else { return "{}" }
  return String(decoding: data, as: UTF8.self)
}
