import WidgetKit

/// Completion-handler `TimelineProvider`, matching `LauncherProvider`'s style.
///
/// The one rule that governs every path here: `completion` must be called
/// exactly once, on every branch including the throw. A provider that returns
/// without completing leaves the system showing its archived snapshot with no
/// timer to replace it, which the user reads as "the widget is broken".
struct WeatherProvider: TimelineProvider {
    /// Hourly: 24 wake-ups a day, well inside the 40-70 WidgetKit grants (15
    /// minutes asks for 96, gets throttled, and produces unpredictable
    /// multi-hour gaps). Each one that fetches is one WeatherKit call, and the
    /// membership includes 500,000 a month across every user, so this number
    /// is also the price of the widget: about 720 calls per placed widget per
    /// month. docs/app-store.md has the arithmetic.
    private static let refreshInterval: TimeInterval = 60 * 60

    /// Never touches disk or network, by contract: `placeholder` is called on
    /// the render path while the system is deciding what to draw, and it has to
    /// return instantly. The asymmetry with `getSnapshot` below is deliberate
    /// and mirrors `LauncherProvider`'s.
    func placeholder(in context: Context) -> WeatherEntry {
        let config = LauncherConfig.default
        return WeatherEntry(
            date: Date(),
            snapshot: .sample,
            theme: config.theme,
            language: config.language,
            unit: config.weather.unit,
            absence: config.weather.absence,
            isSample: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (WeatherEntry) -> Void) {
        let config = ConfigStore.load()
        // The widget gallery must never show a spinner, an empty box or "set
        // your city": the user is deciding whether to add this thing at all.
        // Outside the gallery, the cache is the honest answer and costs no
        // network, under the same rule `getTimeline` draws by: nothing while
        // off or cityless, and only a forecast for the chosen city.
        if context.isPreview {
            completion(entry(config: config, snapshot: .sample, date: Date(), isSample: true))
            return
        }
        completion(entry(config: config, snapshot: config.weather.drawable(WeatherStore.load()), date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeatherEntry>) -> Void) {
        let config = ConfigStore.load()
        let cached = WeatherStore.load()
        let now = Date()

        // Off, or no city picked yet: the empty label, and no request. There
        // is no stand-in city. A forecast for a place the user never chose
        // reads as theirs, and the label already says what to do. A build
        // whose App Group does not share reads no config and lands here too.
        guard let place = config.weather.place else {
            completion(timeline(config: config, snapshot: nil, now: now))
            return
        }

        // The freshness gate. The app reloads every timeline on every config
        // write, and on every relay; without this check, changing a font
        // would spend a WeatherKit call.
        if let cached, cached.isFresh,
           cached.covers(latitude: place.latitude, longitude: place.longitude) {
            completion(timeline(config: config, snapshot: cached, now: now))
            return
        }

        Task {
            let fetched = try? await WeatherFetcher.fetch(
                latitude: place.latitude,
                longitude: place.longitude,
                placeName: place.name)

            if let fetched { WeatherStore.save(fetched) }

            // The cache on every failure: offline, timed out, or WeatherKit
            // refusing the call. But only a cache for the chosen city, see
            // `WeatherSettings.drawable`: just after a change of city a failed
            // fetch says "forecast unavailable" rather than drawing the city
            // the user left as if it were the new one.
            completion(timeline(config: config, snapshot: fetched ?? config.weather.drawable(cached), now: now))
        }
    }

    private func entry(
        config: LauncherConfig,
        snapshot: WeatherSnapshot?,
        date: Date,
        isSample: Bool = false
    ) -> WeatherEntry {
        WeatherEntry(
            date: date,
            snapshot: snapshot,
            theme: config.theme,
            language: config.language,
            unit: config.weather.unit,
            absence: config.weather.absence,
            isSample: isSample)
    }

    /// One entry for now, plus one at the location's next local midnight when
    /// that falls before the next refresh.
    ///
    /// Extra entries inside a single timeline cost nothing from the wake-up
    /// budget — the system already has the data. That second entry is what
    /// stops the leftmost column from naming yesterday during the gap between
    /// midnight and whenever WidgetKit next feels like waking us.
    private func timeline(config: LauncherConfig, snapshot: WeatherSnapshot?, now: Date) -> Timeline<WeatherEntry> {
        let refreshAt = now.addingTimeInterval(Self.refreshInterval)
        var entries = [entry(config: config, snapshot: snapshot, date: now)]

        if let snapshot,
           let midnight = snapshot.nextMidnight(after: now),
           midnight > now, midnight < refreshAt {
            entries.append(entry(config: config, snapshot: snapshot, date: midnight))
        }

        return Timeline(entries: entries, policy: .after(refreshAt))
    }
}
