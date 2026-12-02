import Foundation

/// A WeatherKit condition, reduced to the handful of shapes SF Symbols can draw.
///
/// WeatherKit reports 34 conditions. Rendered at ~22pt in a column about 65pt
/// wide, most of those distinctions are invisible: "isolated thunderstorms"
/// and "strong storms" are the same glyph. So the conditions collapse into
/// buckets here, once, and nothing downstream ever sees WeatherKit's names.
///
/// Stored by raw value in the cache, so the case names are part of the on-disk
/// format — renaming one silently invalidates every cached snapshot (see
/// `init(from:)`, which makes that cost a default icon rather than a decode
/// failure).
///
/// Foundation only, like the relay's rule files: `./scripts/test-weather`
/// compiles this file on the Mac without WidgetKit or WeatherKit.
enum WeatherCondition: String, Codable {
    case clear
    case partlyCloudy
    case cloudy
    case fog
    case drizzle
    case sleet
    case rain
    case heavyRain
    case rainShowers
    case snow
    case snowGrains
    case thunderstorm
    case thunderstormHail

    /// The bucketing table, keyed by WeatherKit's `WeatherCondition.rawValue`,
    /// which is the case name verbatim ("mostlyClear").
    ///
    /// A string and not WeatherKit's enum, so this file needs no WeatherKit and
    /// the table can be read by the tests. TWIN TABLE: `WEATHERKIT_BUCKETS` in
    /// src/domain/forecast.ts maps the same 34 names for the in-app preview,
    /// and src/domain/__tests__/forecast.test.ts holds the two to each other.
    /// Keep one condition per line pattern below, `case "a", "b": self = .x`,
    /// because that test reads it with a regex.
    ///
    /// Anything unlisted, including a condition a future WeatherKit adds,
    /// becomes `.cloudy`: it claims nothing about precipitation and it is never
    /// alarming. Conditions that say nothing about the sky (wind, cold) land
    /// there on purpose.
    init(weatherKit name: String) {
        switch name {
        case "clear", "mostlyClear", "hot": self = .clear
        case "partlyCloudy": self = .partlyCloudy
        case "mostlyCloudy", "cloudy", "breezy", "windy", "frigid": self = .cloudy
        case "foggy", "haze", "smoky", "blowingDust": self = .fog
        case "drizzle": self = .drizzle
        case "freezingDrizzle", "freezingRain", "sleet", "wintryMix": self = .sleet
        case "rain": self = .rain
        case "heavyRain", "tropicalStorm", "hurricane": self = .heavyRain
        case "sunShowers": self = .rainShowers
        case "snow", "heavySnow", "blizzard", "blowingSnow": self = .snow
        case "flurries", "sunFlurries": self = .snowGrains
        case "isolatedThunderstorms", "scatteredThunderstorms", "thunderstorms", "strongStorms": self = .thunderstorm
        case "hail": self = .thunderstormHail
        default: self = .cloudy
        }
    }

    /// Outline variants only, never `.fill`.
    ///
    /// The reference is Apple's own forecast widget, and an outline is what
    /// survives being drawn in a single colour on black: a filled cloud at this
    /// size is a solid blob. Day variants only, because every column summarises
    /// a whole day and a moon over Thursday would be a lie.
    ///
    /// All of these names predate iOS 15, so no `@available` check is needed.
    /// An unknown symbol name does not crash — it draws a "?" box — which is
    /// the other reason to keep the list to old, boring glyphs.
    ///
    /// TWIN: `SYMBOLS` in src/domain/forecast.ts, checked by the same test.
    var symbolName: String {
        switch self {
        case .clear: return "sun.max"
        case .partlyCloudy: return "cloud.sun"
        case .cloudy: return "cloud"
        case .fog: return "cloud.fog"
        case .drizzle: return "cloud.drizzle"
        case .sleet: return "cloud.sleet"
        case .rain: return "cloud.rain"
        case .heavyRain: return "cloud.heavyrain"
        case .rainShowers: return "cloud.sun.rain"
        case .snow: return "cloud.snow"
        case .snowGrains: return "snowflake"
        case .thunderstorm: return "cloud.bolt.rain"
        case .thunderstormHail: return "cloud.hail"
        }
    }

    /// Resilient by the same rule the config types follow: an unknown raw value
    /// falls back instead of throwing.
    ///
    /// The synthesized decoder throws `dataCorrupted` on a case it has never
    /// heard of, and that throw would take the whole cached snapshot with it —
    /// so the day this enum gains a case, an older build reading a newer
    /// build's cache would show nothing at all rather than one wrong icon.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = WeatherCondition(rawValue: raw) ?? .cloudy
    }
}
