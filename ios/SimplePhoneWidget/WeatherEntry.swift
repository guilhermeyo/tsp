import WidgetKit

/// One rendered state of the weather widget.
///
/// The three config values are copied in rather than read from the store by the
/// view, for the same reason `LauncherEntry` copies `apps` and `theme`: a
/// timeline can hold entries for future dates, and a view that read the store
/// at draw time would render whatever the config says THEN, not what the entry
/// was built from.
struct WeatherEntry: TimelineEntry {
    let date: Date
    /// Nil when there is nothing to draw for the settings as they are: weather
    /// off, no city, or no forecast for the chosen city yet. `absence` says
    /// which. A stale forecast for the chosen city is still drawn, because it
    /// is still information.
    let snapshot: WeatherSnapshot?
    let theme: Theme
    /// BCP-47, from `config.language`. Weekday abbreviations are formatted with
    /// exactly this and never with the device locale, or the widget would speak
    /// a different language than the app it belongs to.
    let language: String
    let unit: TemperatureUnit
    /// What the empty label says when there is no strip to draw.
    let absence: WeatherAbsence
    /// The invented forecast of the gallery and the placeholder. It is not
    /// Apple's data, so it is not drawn under Apple's mark.
    let isSample: Bool
}
