import Foundation

/// One column of the strip: a day, its shape, and how warm it gets.
struct WeatherDay: Codable, Equatable {
    /// NOON of the day, never its midnight.
    ///
    /// WeatherKit hands over the midnight that starts each day. Anchoring at
    /// noon leaves twelve hours of slack in each direction, so a timezone
    /// mistake anywhere downstream — a calendar left on the wrong zone, a DST
    /// jump, a formatter that forgot — still lands the weekday label on the
    /// right day. Midnight has zero slack in one direction and is the classic
    /// way to render "thu" over Wednesday's data.
    let date: Date
    let condition: WeatherCondition
    /// ALWAYS Celsius. The unit is a display choice applied at render, so
    /// toggling C/F costs no network round trip and cannot invalidate a good
    /// cache.
    let highC: Double
    let lowC: Double
}

/// One day as WeatherKit hands it over, before it is anchored. Plain values,
/// so the fetcher is the only file that has to import WeatherKit.
struct ForecastDay: Equatable {
    /// The midnight that starts the day.
    let start: Date
    /// WeatherKit's `WeatherCondition.rawValue`, unmapped.
    let condition: String
    let highC: Double
    let lowC: Double
}

/// Everything one fetch produced, and the only thing the cache stores.
///
/// The encoded shape is part of the on-disk format under `weather_cache`. Keep
/// it field for field, so a cache left by an older build still decodes and the
/// widget never has to start from nothing after an update.
struct WeatherSnapshot: Codable, Equatable {
    let placeName: String
    let latitude: Double
    let longitude: Double
    /// The offset from UTC under which this forecast's days start at
    /// midnight. Read off the days themselves, see `utcOffset(ofMidnight:)`:
    /// WeatherKit returns no time zone at all.
    let utcOffsetSeconds: Int
    /// Nil when the model run had no current reading for this point. Celsius.
    let currentC: Double?
    let currentCondition: WeatherCondition?
    let days: [WeatherDay]
    let fetchedAt: Date

    /// How long a forecast is considered good enough to render without asking
    /// the network again.
    ///
    /// Slightly shorter than the hourly refresh policy, so a scheduled wake
    /// always refetches, while the extra wake-ups triggered by
    /// `ConfigStore.save`'s `reloadAllTimelines()` (every config write in the
    /// app also wakes this provider) cost no WeatherKit call.
    private static let freshnessWindow: TimeInterval = 55 * 60

    var timeZone: TimeZone {
        TimeZone(secondsFromGMT: utcOffsetSeconds) ?? .current
    }

    /// A calendar pinned to the zone the forecast's days were cut in, which is
    /// the only calendar any date question here may be asked in. Asking it in
    /// any other zone moves the midnight the strip shifts at.
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    var isFresh: Bool {
        let age = Date().timeIntervalSince(fetchedAt)
        // A negative age means the clock moved backwards (timezone change,
        // manual set, NTP correction). Treat it as stale: refetching is cheap,
        // and a snapshot from the future never expires on its own.
        return age >= 0 && age < Self.freshnessWindow
    }

    /// Whether this snapshot is about the place we are being asked to render.
    ///
    /// The freshness gate alone is not enough: a snapshot fetched two minutes
    /// ago for the city the user just changed AWAY from is perfectly fresh and
    /// completely wrong. Two decimals is the precision the app stores a city
    /// at, so this compares like with like.
    func covers(latitude: Double, longitude: Double) -> Bool {
        Self.grid(self.latitude) == Self.grid(latitude)
            && Self.grid(self.longitude) == Self.grid(longitude)
    }

    /// Two decimals as an integer, so the comparison never depends on how a
    /// division rounds.
    private static func grid(_ value: Double) -> Int {
        Int((value * 100).rounded())
    }

    /// The columns still worth showing at `date`, oldest first.
    ///
    /// Yesterday's column is not merely useless, it is actively misleading: it
    /// would put the wrong weekday under the leftmost slot, which is the one
    /// glance anybody actually gives this widget.
    func days(from date: Date) -> [WeatherDay] {
        let startOfToday = calendar.startOfDay(for: date)
        return days.filter { $0.date >= startOfToday }
    }

    /// Whether `currentC` may still be shown as "now".
    ///
    /// A current reading is a point in time; the moment the location's day
    /// rolls over, it belongs to a day that is no longer on screen and the
    /// first column has to fall back to that day's high.
    func currentIsValid(at date: Date) -> Bool {
        calendar.isDate(fetchedAt, inSameDayAs: date)
    }

    /// The next local midnight at the forecast location, which is when the
    /// strip has to shift left by one column.
    ///
    /// Computed with calendar arithmetic rather than +86400 so a DST boundary
    /// lands on the real midnight rather than an hour off it.
    func nextMidnight(after date: Date) -> Date? {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))
    }

    /// Plausible weather, for `placeholder(in:)` and the widget gallery.
    ///
    /// Built relative to now so the weekday labels read correctly whenever the
    /// gallery is opened; a hardcoded week would show last year's days.
    static let sample: WeatherSnapshot = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()

        let conditions: [WeatherCondition] = [.clear, .partlyCloudy, .cloudy, .rain, .partlyCloudy]
        let highs: [Double] = [28, 26, 24, 22, 25]
        let lows: [Double] = [17, 16, 15, 15, 16]

        let days = (0..<5).map { offset in
            WeatherDay(
                date: calendar.date(byAdding: .day, value: offset, to: noon) ?? noon,
                condition: conditions[offset],
                highC: highs[offset],
                lowC: lows[offset])
        }

        // No place: the strip never prints one, and a sample naming a real
        // city would read as a forecast for it.
        return WeatherSnapshot(
            placeName: "",
            latitude: 0,
            longitude: 0,
            utcOffsetSeconds: TimeZone.current.secondsFromGMT(),
            currentC: 24,
            currentCondition: .clear,
            days: days,
            fetchedAt: Date())
    }()
}

extension WeatherSnapshot {
    /// The cached shape, built from what one WeatherKit call returned. Nil when
    /// no day survived: rendering an empty strip over a perfectly good cache
    /// would be a downgrade, so the caller keeps what it had.
    ///
    /// Every input is a plain value and time is an argument, so
    /// `./scripts/test-weather` runs this exactly as the widget does.
    static func build(
        placeName: String,
        latitude: Double,
        longitude: Double,
        currentC: Double?,
        currentCondition: String?,
        days forecast: [ForecastDay],
        fetchedAt: Date,
        deviceTimeZone: TimeZone
    ) -> WeatherSnapshot? {
        let usable = forecast
            .filter { $0.highC.isFinite && $0.lowC.isFinite }
            .sorted { $0.start < $1.start }
        guard let first = usable.first else { return nil }

        let offset = utcOffset(ofMidnight: first.start, longitude: longitude, device: deviceTimeZone)

        // Twelve hours after midnight lands at 11:00 or 13:00 across a DST
        // boundary, which is still unambiguously the same day.
        let days = usable.map { day in
            WeatherDay(
                date: day.start.addingTimeInterval(12 * 60 * 60),
                condition: WeatherCondition(weatherKit: day.condition),
                highC: day.highC,
                lowC: day.lowC)
        }

        return WeatherSnapshot(
            placeName: placeName,
            latitude: latitude,
            longitude: longitude,
            utcOffsetSeconds: offset,
            currentC: currentC.flatMap { $0.isFinite ? $0 : nil },
            currentCondition: currentCondition.map(WeatherCondition.init(weatherKit:)),
            days: days,
            fetchedAt: fetchedAt)
    }

    /// The offset from UTC under which `midnight` is 00:00.
    ///
    /// WeatherKit's Swift API returns no time zone and does not document which
    /// one it cuts the days in; the one public report says the DEVICE's, not
    /// the location's. So nothing here assumes either. The offset is read off
    /// the date itself, which pins it modulo a day: -11h and +13h both put
    /// midnight at 11:00 UTC. The device's own offset wins that tie when it is
    /// one of the two, which is the case whenever the report is right, and
    /// otherwise the one nearer the place's solar time does, which is right
    /// for every inhabited zone but the few that sit across the date line from
    /// their longitude (Samoa, Tonga, eastern Kiribati).
    ///
    /// Only the weekday LABELS depend on that tie. Midnight is the same
    /// instant under both candidates, so the strip shifts at the right moment
    /// either way.
    static func utcOffset(ofMidnight midnight: Date, longitude: Double, device: TimeZone) -> Int {
        let day = 24 * 60 * 60
        let seconds = Int(midnight.timeIntervalSince1970.rounded())
        // midnight + offset is a whole number of days, so offset ≡ -seconds.
        let residue = ((-seconds % day) + day) % day
        // UTC-12 to UTC+14 is every offset in use.
        let candidates = [residue - day, residue].filter { (-12 * 3600)...(14 * 3600) ~= $0 }

        let preferred = device.secondsFromGMT(for: midnight)
        if candidates.contains(preferred) { return preferred }

        let solar = Int(longitude / 15 * 3600)
        return candidates.min { abs($0 - solar) < abs($1 - solar) } ?? preferred
    }
}
