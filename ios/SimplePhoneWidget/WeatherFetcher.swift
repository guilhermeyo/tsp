import CoreLocation
import Foundation
import os
import WeatherKit

/// The widget's one network call: today and the days ahead, from WeatherKit.
///
/// Named so it cannot be mistaken for WeatherKit's own `WeatherService`, which
/// is spelled out in full below for the same reason. The extension needs the
/// `com.apple.developer.weatherkit` entitlement AND the WeatherKit app service
/// enabled on its App ID (`com.guilherme44.tsp.widget`), separately from the
/// app's; without the service every call fails authentication and the strip
/// keeps rendering the cache. See docs/native-notes.md, part 5.
enum WeatherFetcher {
    enum Failure: Error {
        /// WeatherKit did not answer in time. See `timeout`.
        case timedOut
        /// The answer carried no usable day. Thrown so the provider keeps the
        /// cache instead of drawing an empty strip over it.
        case emptyForecast
    }

    /// A widget that hangs is worse than a widget showing yesterday's
    /// forecast: while the provider is blocked, the system keeps displaying
    /// its archived snapshot, which can be hours old and has no way to say so.
    /// Failing fast into the cache is strictly better.
    private static let timeout: TimeInterval = 10

    private static let log = Logger(subsystem: "com.guilherme44.tsp.widget", category: "weather")

    static func fetch(latitude: Double, longitude: Double, placeName: String) async throws -> WeatherSnapshot {
        let location = CLLocation(latitude: latitude, longitude: longitude)

        let current: CurrentWeather
        let daily: Forecast<DayWeather>
        do {
            // One call, both datasets: WeatherKit's allowance counts calls.
            (current, daily) = try await firstOf(timeout: timeout) {
                try await WeatherKit.WeatherService.shared.weather(for: location, including: .current, .daily)
            }
        } catch {
            // The error only, never the place: these lines reach sysdiagnoses.
            log.error("WeatherKit failed: \(String(describing: error), privacy: .public)")
            throw error
        }

        // Celsius on the way in, always. The unit is a display choice applied
        // at render, so switching it costs no call and cannot spoil the cache.
        let days = daily.forecast.map { day in
            ForecastDay(
                start: day.date,
                condition: day.condition.rawValue,
                highC: day.highTemperature.converted(to: .celsius).value,
                lowC: day.lowTemperature.converted(to: .celsius).value)
        }

        guard let snapshot = WeatherSnapshot.build(
            placeName: placeName,
            latitude: latitude,
            longitude: longitude,
            currentC: current.temperature.converted(to: .celsius).value,
            currentCondition: current.condition.rawValue,
            days: days,
            fetchedAt: Date(),
            deviceTimeZone: .current)
        else { throw Failure.emptyForecast }

        // The success line beside the failure one, so a device log answers
        // "does WeatherKit work here" without a screenshot. A count, no place.
        log.notice("WeatherKit forecast: \(snapshot.days.count, privacy: .public) days")
        return snapshot
    }

    /// `operation`, or `Failure.timedOut` once `timeout` passes, whichever is
    /// first.
    ///
    /// Not a task group. A group waits for every child before it returns, even
    /// after `cancelAll()`, so a WeatherKit call that ignores cancellation
    /// would hold the "timed out" answer hostage for as long as it hangs. Here
    /// the loser is cancelled and simply never heard from again.
    private static func firstOf<T>(
        timeout: TimeInterval,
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
                    continuation.resume(throwing: Failure.timedOut)
                }
            }
        }
    }
}
