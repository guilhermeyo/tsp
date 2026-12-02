// Tests for the weather widget's pure rules: how WeatherKit's answer becomes
// the cached snapshot, and how that snapshot decides what the strip shows.
//
//     ./scripts/test-weather
//
// WeatherKit itself never runs here: the fetcher hands `WeatherSnapshot.build`
// plain values, and these cases hand it the same. Time is always an argument,
// never the clock, so every case is deterministic.

import Foundation

@main
enum WeatherTests {
  static var failures = 0

  static func check(_ condition: Bool, _ what: String) {
    if condition {
      print("  ok    \(what)")
    } else {
      print("  FAIL  \(what)")
      failures += 1
    }
  }

  static let hour = 3600

  static func zone(_ identifier: String) -> TimeZone { TimeZone(identifier: identifier)! }

  /// Local midnight of a civil date, in a zone.
  static func midnight(_ year: Int, _ month: Int, _ day: Int, in zone: TimeZone) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    return calendar.date(from: DateComponents(year: year, month: month, day: day))!
  }

  /// Five days cut at midnight in `zone`, starting on 2026-12-02.
  static func forecast(in zone: TimeZone, count: Int = 5) -> [ForecastDay] {
    (0..<count).map { offset in
      ForecastDay(
        start: midnight(2026, 12, 2 + offset, in: zone),
        condition: "partlyCloudy",
        highC: 25 + Double(offset),
        lowC: 15)
    }
  }

  static func snapshot(in zone: TimeZone, device: TimeZone, longitude: Double = -48.85) -> WeatherSnapshot? {
    WeatherSnapshot.build(
      placeName: "Joinville", latitude: -26.3, longitude: longitude,
      currentC: 21.4, currentCondition: "rain",
      days: forecast(in: zone), fetchedAt: midnight(2026, 12, 2, in: zone).addingTimeInterval(9 * 3600),
      deviceTimeZone: device)
  }

  // MARK: - Conditions

  static func testConditionsBucketIntoGlyphs() {
    check(WeatherCondition(weatherKit: "mostlyClear") == .clear, "mostly clear draws a sun")
    check(WeatherCondition(weatherKit: "isolatedThunderstorms") == .thunderstorm, "every storm draws the storm glyph")
    check(WeatherCondition(weatherKit: "freezingRain") == .sleet, "freezing rain draws sleet")
    check(WeatherCondition(weatherKit: "sunFlurries") == .snowGrains, "flurries draw a single flake")
    check(WeatherCondition(weatherKit: "hurricane") == .heavyRain, "a hurricane draws heavy rain")
    check(WeatherCondition(weatherKit: "smoky") == .fog, "smoke draws fog")
  }

  /// A condition a later WeatherKit adds must cost one plain icon, not a crash.
  static func testAnUnknownConditionClaimsNothing() {
    check(WeatherCondition(weatherKit: "volcanicAsh") == .cloudy, "an unknown condition is cloudy")
    check(WeatherCondition(weatherKit: "MostlyClear") == .cloudy,
          "the REST API's capitalised spelling is not the Swift raw value")
  }

  // MARK: - The offset the days were cut at

  static func offset(_ zone: TimeZone, device: TimeZone, longitude: Double) -> Int {
    WeatherSnapshot.utcOffset(
      ofMidnight: midnight(2026, 12, 2, in: zone), longitude: longitude, device: device)
  }

  /// What the one public report says WeatherKit does: days cut on the phone.
  static func testDaysCutOnThePhoneReadAsThePhone() {
    let saoPaulo = zone("America/Sao_Paulo")
    check(offset(saoPaulo, device: saoPaulo, longitude: -48.85) == -3 * hour, "the phone's own city")
    check(offset(saoPaulo, device: saoPaulo, longitude: 139.69) == -3 * hour,
          "Tokyo fetched from Brazil, if the days were cut in Brazil")
  }

  /// And the other possibility, days cut where the weather is.
  static func testDaysCutAtTheLocationReadAsTheLocation() {
    let saoPaulo = zone("America/Sao_Paulo")
    check(offset(zone("Asia/Tokyo"), device: saoPaulo, longitude: 139.69) == 9 * hour, "Tokyo")
    check(offset(zone("Asia/Kolkata"), device: saoPaulo, longitude: 77.2) == 19_800, "half-hour zones")
    check(offset(zone("Asia/Kathmandu"), device: saoPaulo, longitude: 85.3) == 20_700, "quarter-hour zones")
    check(offset(zone("Pacific/Honolulu"), device: saoPaulo, longitude: -157.8) == -10 * hour, "Honolulu")
  }

  /// -11h and +13h share a midnight. Auckland in December is the big city
  /// that sits on that tie.
  static func testTheTieAcrossTheDateLine() {
    let auckland = zone("Pacific/Auckland")
    check(offset(auckland, device: zone("America/Sao_Paulo"), longitude: 174.76) == 13 * hour,
          "Auckland from abroad, by its longitude")
    check(offset(auckland, device: auckland, longitude: 174.76) == 13 * hour, "Auckland at home")
    let apia = zone("Pacific/Apia")
    check(offset(apia, device: apia, longitude: -171.76) == 13 * hour,
          "Samoa at home, where the longitude alone would say -11")
  }

  // MARK: - Building the snapshot

  static func testDaysAreAnchoredAtNoon() {
    let saoPaulo = zone("America/Sao_Paulo")
    guard let built = snapshot(in: saoPaulo, device: saoPaulo) else {
      return check(false, "a five-day forecast builds")
    }
    check(built.days.count == 5, "every day is kept, not only five")
    check(built.days.first?.date == midnight(2026, 12, 2, in: saoPaulo).addingTimeInterval(12 * 3600),
          "the first day is anchored at its noon")
    check(built.days.first?.condition == .partlyCloudy, "a day's condition is bucketed")
    check(built.currentCondition == .rain, "the current condition is bucketed")
    check(built.currentC == 21.4 && built.days.first?.highC == 25, "temperatures pass through in Celsius")
  }

  static func testAnEmptyForecastBuildsNothing() {
    let none = WeatherSnapshot.build(
      placeName: "x", latitude: 0, longitude: 0, currentC: 20, currentCondition: "clear",
      days: [], fetchedAt: Date(), deviceTimeZone: .current)
    check(none == nil, "no day, no snapshot, so the cache survives")

    let broken = WeatherSnapshot.build(
      placeName: "x", latitude: 0, longitude: 0, currentC: .nan, currentCondition: nil,
      days: [ForecastDay(start: Date(timeIntervalSince1970: 0), condition: "clear", highC: .nan, lowC: 10)],
      fetchedAt: Date(), deviceTimeZone: .current)
    check(broken == nil, "a day with no real temperature is dropped, not drawn as nan")
  }

  static func testOutOfOrderDaysAreSorted() {
    let saoPaulo = zone("America/Sao_Paulo")
    let built = WeatherSnapshot.build(
      placeName: "x", latitude: 0, longitude: -48.85, currentC: .nan, currentCondition: nil,
      days: forecast(in: saoPaulo).reversed(), fetchedAt: Date(), deviceTimeZone: saoPaulo)
    check(built?.days.map(\.highC) == [25, 26, 27, 28, 29], "days come out oldest first")
    check(built?.currentC == nil, "a current reading that is not a number is no reading")
  }

  // MARK: - What the strip shows, and when it moves

  static func testTheStripShiftsAtMidnight() {
    let saoPaulo = zone("America/Sao_Paulo")
    guard let built = snapshot(in: saoPaulo, device: saoPaulo) else {
      return check(false, "a five-day forecast builds")
    }
    let lastMinute = midnight(2026, 12, 3, in: saoPaulo).addingTimeInterval(-60)
    let firstMinute = midnight(2026, 12, 3, in: saoPaulo).addingTimeInterval(60)
    check(built.days(from: lastMinute).count == 5, "today is still on screen at 23:59")
    check(built.days(from: firstMinute).count == 4, "yesterday is gone at 00:01")
    check(built.currentIsValid(at: lastMinute), "the current reading belongs to its own day")
    check(!built.currentIsValid(at: firstMinute), "and not to the next one")
    check(built.nextMidnight(after: lastMinute) == midnight(2026, 12, 3, in: saoPaulo),
          "the next entry is due at local midnight")
  }

  static func testTheCacheIsForOnePlace() {
    let saoPaulo = zone("America/Sao_Paulo")
    guard let built = snapshot(in: saoPaulo, device: saoPaulo) else {
      return check(false, "a five-day forecast builds")
    }
    check(built.covers(latitude: -26.3, longitude: -48.85), "the same city is covered")
    check(built.covers(latitude: -26.304, longitude: -48.849), "at the two decimals the app stores")
    check(!built.covers(latitude: -23.55, longitude: -46.63), "another city is not")
  }

  // MARK: - The cache on disk

  /// A cache an older build wrote: JSONEncoder's default dates, seconds since
  /// 2001. The shape must keep decoding, or an update blanks the strip.
  static func testAnOlderBuildsCacheStillDecodes() {
    let json = """
      {"placeName":"Joinville","latitude":-26.3,"longitude":-48.85,"utcOffsetSeconds":-10800,
       "currentC":21.4,"currentCondition":"partlyCloudy",
       "days":[{"date":786024000,"condition":"rain","highC":25,"lowC":18},
               {"date":786110400,"condition":"volcanicAsh","highC":26,"lowC":17}],
       "fetchedAt":786000000}
      """
    let decoded = try? JSONDecoder().decode(WeatherSnapshot.self, from: Data(json.utf8))
    check(decoded?.days.count == 2, "an older cache decodes")
    check(decoded?.days.last?.condition == .cloudy, "an unknown glyph in it costs one icon")
    check(decoded?.timeZone.secondsFromGMT() == -10800, "its offset is read back")
  }

  // MARK: - What the widget may draw

  static func settings(_ json: String) -> WeatherSettings {
    (try? JSONDecoder().decode(WeatherSettings.self, from: Data(json.utf8))) ?? .default
  }

  static let joinvilleOn = settings(#"{"enabled":true,"latitude":-26.3,"longitude":-48.85,"placeName":"Joinville"}"#)

  /// The city changed and the fetch failed: the old city's week must not be
  /// drawn as the new one's.
  static func testOnlyTheChosenCityIsDrawn() {
    let saoPaulo = zone("America/Sao_Paulo")
    let cached = snapshot(in: saoPaulo, device: saoPaulo)
    check(joinvilleOn.drawable(cached) != nil, "the chosen city's cache is drawn")
    let lisbon = settings(#"{"enabled":true,"latitude":38.71,"longitude":-9.14,"placeName":"Lisboa"}"#)
    check(lisbon.drawable(cached) == nil, "another city's cache is not")
    check(lisbon.absence == .unavailable, "and the label says the forecast is unavailable")
  }

  static func testOffAndCitylessDrawNothing() {
    let saoPaulo = zone("America/Sao_Paulo")
    let cached = snapshot(in: saoPaulo, device: saoPaulo)
    let off = settings(#"{"enabled":false,"latitude":-26.3,"longitude":-48.85,"placeName":"Joinville"}"#)
    check(off.drawable(cached) == nil, "switched off draws no cache")
    check(off.absence == .off, "and says weather is off, not to set a city")
    check(WeatherSettings.default.drawable(cached) == nil, "no city draws no cache")
    check(WeatherSettings.default.absence == .noCity, "and asks for a city")
  }

  // MARK: - Settings

  static func testOnlyAChosenCityIsFetched() {
    let decode = { (json: String) in try? JSONDecoder().decode(WeatherSettings.self, from: Data(json.utf8)) }
    check(decode(#"{"enabled":true,"latitude":-26.3,"longitude":-48.85,"placeName":"Joinville","unit":"celsius"}"#)?
            .place?.name == "Joinville", "a chosen city is fetched")
    check(decode(#"{"enabled":true,"latitude":null,"longitude":null,"placeName":"","unit":"celsius"}"#)?
            .place == nil, "no city, no request")
    check(decode(#"{"enabled":false,"latitude":-26.3,"longitude":-48.85,"placeName":"Joinville"}"#)?
            .place == nil, "switched off, no request")
    check(decode(#"{"enabled":true,"latitude":-26.3,"placeName":"Joinville","unit":"kelvin"}"#)?
            .place == nil, "half a coordinate is not a place")
    check(WeatherSettings.default.place == nil, "the default has no city")
  }

  // MARK: - The deadline

  /// A wait that ignores cancellation, like a framework call that hangs.
  static func stubborn(_ seconds: Double) async -> Int {
    await withCheckedContinuation { continuation in
      DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { continuation.resume(returning: 1) }
    }
  }

  static func testTheFasterSideWins() async {
    let value = try? await firstOf(timeout: 1) { 42 }
    check(value == 42, "an answer before the deadline is returned")

    let fired = Flag()
    let started = Date()
    do {
      _ = try await firstOf(timeout: 0.05, onTimeout: { fired.set() }) { await stubborn(2) }
      check(false, "a hung call is cut off at the deadline")
    } catch {
      check(error is DeadlinePassed, "a hung call is cut off at the deadline")
      check(Date().timeIntervalSince(started) < 0.5, "without waiting for the call to give up")
      check(fired.value, "and the caller is told, to cancel its own work")
    }

    let quiet = Flag()
    _ = try? await firstOf(timeout: 1, onTimeout: { quiet.set() }) { 1 }
    check(!quiet.value, "a call that answers never fires the timeout")
  }

  static func testErrorsAndCancellationPassThrough() async {
    struct Boom: Error {}
    do {
      _ = try await firstOf(timeout: 1) { () async throws -> Int in throw Boom() }
      check(false, "the call's own error comes back")
    } catch {
      check(error is Boom, "the call's own error comes back")
    }

    let started = Date()
    let task = Task { try await firstOf(timeout: 5) { await stubborn(2) } }
    try? await Task.sleep(nanoseconds: 50_000_000)
    task.cancel()
    let result = await task.result
    if case .failure(let error) = result {
      check(error is CancellationError, "cancelling the caller cancels the race")
    } else {
      check(false, "cancelling the caller cancels the race")
    }
    check(Date().timeIntervalSince(started) < 0.5, "at once, not when the call gives up")
  }

  final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var raised = false
    func set() { lock.withLock { raised = true } }
    var value: Bool { lock.withLock { raised } }
  }

  static func main() async {
    testConditionsBucketIntoGlyphs()
    testAnUnknownConditionClaimsNothing()

    testDaysCutOnThePhoneReadAsThePhone()
    testDaysCutAtTheLocationReadAsTheLocation()
    testTheTieAcrossTheDateLine()

    testDaysAreAnchoredAtNoon()
    testAnEmptyForecastBuildsNothing()
    testOutOfOrderDaysAreSorted()

    testTheStripShiftsAtMidnight()
    testTheCacheIsForOnePlace()
    testAnOlderBuildsCacheStillDecodes()
    testOnlyAChosenCityIsFetched()
    testOnlyTheChosenCityIsDrawn()
    testOffAndCitylessDrawNothing()

    await testTheFasterSideWins()
    await testErrorsAndCancellationPassThrough()

    print("")
    if failures == 0 {
      print("weather: all cases pass")
      exit(0)
    }
    print("weather: \(failures) failing")
    exit(1)
  }
}
