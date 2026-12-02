import CoreLocation
import Foundation
import os
import UIKit
import WeatherKit

/// Plain values to a JSON string, the only shape that crosses into JS here.
/// See `writeConfigJSON` for why the boundary is stringly typed.
func jsonString<T: Encodable>(_ value: T) -> String {
  guard let data = try? JSONEncoder().encode(value) else { return "{}" }
  return String(decoding: data, as: UTF8.self)
}

/// The in-app preview's forecast, and the Apple Weather attribution shown
/// beside it.
///
/// The widget fetches its own forecast in its own process (WeatherFetcher.swift)
/// and owns `weather_cache`; this side only ever reads WeatherKit for the
/// screen the user is looking at. Both processes are signed with
/// `com.apple.developer.weatherkit`, and each App ID needs the WeatherKit app
/// service enabled, separately. See docs/native-notes.md, part 5.
enum WeatherForecast {
  private static let log = Logger(subsystem: "com.guilherme44.tsp", category: "weather")

  /// The same ten seconds the widget allows, for the same reason: a card
  /// that says Loading for as long as iOS takes to give up is worse than one
  /// that says it failed.
  private static let timeout: TimeInterval = 10

  /// What crosses to JS. Raw WeatherKit condition names, not glyphs: the
  /// bucketing happens in src/domain/forecast.ts, where it is tested, and is
  /// held to the widget's Swift copy there.
  private struct Payload: Encodable {
    struct Day: Encodable {
      /// The midnight that starts the day, in milliseconds since 1970, which
      /// is what a JS `Date` takes.
      let startMs: Double
      let condition: String
      let highC: Double
      let lowC: Double
    }

    let currentC: Double?
    let currentCondition: String
    let days: [Day]
  }

  /// The last answers, per place, so coming back to the Weather screen costs
  /// no WeatherKit call. The membership's 500,000 calls a month are shared by
  /// every user and every Unio app that uses WeatherKit, and a preview that
  /// fetched on every visit would spend them on nothing new. Thirty minutes:
  /// shorter than the widget's hour, so the preview is never staler than the
  /// strip it previews. Memory only; a new launch asks again.
  private static let memoLifetime: TimeInterval = 30 * 60
  private static let memoLock = NSLock()
  nonisolated(unsafe) private static var memo: [String: (at: Date, json: String)] = [:]

  /// Celsius only. The unit is applied in JS, so switching it costs no call.
  static func fetchJSON(latitude: Double, longitude: Double) async throws -> String {
    // Two decimals, the precision a city is stored at, so the key is the place.
    let key = String(format: "%.2f,%.2f", latitude, longitude)
    let remembered = memoLock.withLock { memo[key] }
    if let remembered, remembered.at.timeIntervalSinceNow > -memoLifetime {
      return remembered.json
    }

    let location = CLLocation(latitude: latitude, longitude: longitude)
    do {
      let (current, daily) = try await firstOf(timeout: timeout) {
        try await WeatherService.shared.weather(for: location, including: .current, .daily)
      }
      let days = daily.forecast.compactMap { day -> Payload.Day? in
        let high = day.highTemperature.converted(to: .celsius).value
        let low = day.lowTemperature.converted(to: .celsius).value
        // JSONEncoder throws on a NaN, and one bad day must not cost the rest.
        guard high.isFinite, low.isFinite else { return nil }
        return Payload.Day(
          startMs: day.date.timeIntervalSince1970 * 1000,
          condition: day.condition.rawValue,
          highC: high,
          lowC: low)
      }
      let now = current.temperature.converted(to: .celsius).value
      // The success line beside the failure one. A count, no place.
      log.notice("WeatherKit forecast: \(days.count, privacy: .public) days")
      let json = jsonString(Payload(
        currentC: now.isFinite ? now : nil,
        currentCondition: current.condition.rawValue,
        days: days))
      // Failures are never remembered: the next visit should try again.
      memoLock.withLock {
        memo = memo.filter { $0.value.at.timeIntervalSinceNow > -memoLifetime }
        memo[key] = (Date(), json)
      }
      return json
    } catch {
      // The error only, never the place.
      log.error("WeatherKit forecast failed: \(String(describing: error), privacy: .public)")
      throw error
    }
  }
}

/// The Apple Weather mark and the legal link, kept on disk so the Weather
/// screen can show them offline.
///
/// WeatherKit's terms require both wherever its data is shown. The mark is an
/// image Apple serves and may change, so it is fetched through
/// `WeatherService.shared.attribution` rather than bundled, and refreshed
/// weekly. Until the first fetch succeeds the screen draws the text form,
/// "\u{F8FF} Weather", and links Apple's data-source page.
///
/// App-only: the metadata goes in the app's own standard defaults and the
/// images in its Application Support. Nothing here touches the App Group,
/// whose keys have one writer each.
enum WeatherAttributionStore {
  private static let key = "weather_attribution"
  private static let folder = "WeatherAttribution"
  private static let lightFile = "combined-mark-light.png"
  private static let darkFile = "combined-mark-dark.png"
  private static let refreshAfter: TimeInterval = 7 * 24 * 60 * 60
  /// When the link arrived but the images did not, how long to keep drawing
  /// the text form before asking again, so a failing download is not retried
  /// on every visit to the screen.
  private static let retryMarksAfter: TimeInterval = 60 * 60

  /// Apple's own page of WeatherKit's data sources, the link its get-started
  /// guide gives. Shown only before the first attribution fetch succeeds.
  private static let fallbackLegalPage = "https://developer.apple.com/weatherkit/data-source-attribution/"

  private static let log = Logger(subsystem: "com.guilherme44.tsp", category: "weather")

  /// What is stored. File NAMES, never paths: the app's container moves on
  /// every update, so an absolute path saved today is wrong tomorrow.
  private struct Stored: Codable {
    let legalPageURL: String
    let hasMarks: Bool
    /// Width over height of the combined mark, so JS can size it without
    /// decoding the image.
    let markAspectRatio: Double?
    let fetchedAt: Date
  }

  private struct Payload: Encodable {
    let legalPageURL: String
    /// `file://` URLs, or nil to draw the text form.
    let markLight: String?
    let markDark: String?
    let markAspectRatio: Double?
  }

  /// Never throws: the worst case is the text form and the fallback link,
  /// which is still a complete attribution.
  static func loadJSON() async -> String {
    let stored = load()
    if let stored {
      let age = Date().timeIntervalSince(stored.fetchedAt)
      if stored.hasMarks, age >= 0, age < refreshAfter, marksExist() {
        return jsonString(payload(stored))
      }
      if !stored.hasMarks, age >= 0, age < retryMarksAfter {
        return jsonString(payload(stored))
      }
    }
    if let fresh = try? await firstOf(timeout: 10, { try await refresh() }) {
      return jsonString(payload(fresh))
    }
    return jsonString(payload(stored))
  }

  private static func refresh() async throws -> Stored {
    let attribution: WeatherAttribution
    do {
      attribution = try await WeatherService.shared.attribution
    } catch {
      log.error("WeatherKit attribution failed: \(String(describing: error), privacy: .public)")
      throw error
    }

    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 8
    configuration.waitsForConnectivity = false
    let session = URLSession(configuration: configuration)

    // Both or neither: a light mark with no dark one would put a black logo
    // on a black screen the first time the theme flips.
    var aspect: Double?
    var hasMarks = false
    if let (light, _) = try? await session.data(from: attribution.combinedMarkLightURL),
       let (dark, _) = try? await session.data(from: attribution.combinedMarkDarkURL),
       let image = UIImage(data: light), image.size.height > 0, UIImage(data: dark) != nil,
       let directory = directory() {
      do {
        try light.write(to: directory.appendingPathComponent(lightFile), options: .atomic)
        try dark.write(to: directory.appendingPathComponent(darkFile), options: .atomic)
        aspect = Double(image.size.width / image.size.height)
        hasMarks = true
      } catch {
        hasMarks = false
      }
    }

    let stored = Stored(
      legalPageURL: attribution.legalPageURL.absoluteString,
      hasMarks: hasMarks,
      markAspectRatio: aspect,
      fetchedAt: Date())
    if let data = try? JSONEncoder().encode(stored) {
      UserDefaults.standard.set(data, forKey: key)
    }
    return stored
  }

  private static func load() -> Stored? {
    guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
    return try? JSONDecoder().decode(Stored.self, from: data)
  }

  private static func directory() -> URL? {
    guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    else { return nil }
    let directory = base.appendingPathComponent(folder, isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  private static func marksExist() -> Bool {
    guard let directory = directory() else { return false }
    return [lightFile, darkFile].allSatisfy {
      FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path)
    }
  }

  private static func payload(_ stored: Stored?) -> Payload {
    guard let stored else {
      return Payload(legalPageURL: fallbackLegalPage, markLight: nil, markDark: nil, markAspectRatio: nil)
    }
    let directory = stored.hasMarks && marksExist() ? directory() : nil
    return Payload(
      legalPageURL: stored.legalPageURL,
      markLight: directory?.appendingPathComponent(lightFile).absoluteString,
      markDark: directory?.appendingPathComponent(darkFile).absoluteString,
      markAspectRatio: directory == nil ? nil : stored.markAspectRatio)
  }
}
