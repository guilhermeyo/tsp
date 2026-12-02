import Foundation

/// Celsius or Fahrenheit, resolved by the app and stored concretely.
///
/// There is no `.system` case on purpose. The app reads the region once, on
/// first run, and writes the answer; the widget never has to resolve anything.
/// It is the same rule `quotes.durationMs` follows: whatever can be decided in
/// one place is decided in the app, so this side stays a reader.
///
/// The forecast is always FETCHED in Celsius and converted at render, so
/// changing this costs no network round trip and cannot invalidate a good
/// cache.
enum TemperatureUnit: String, Codable, CaseIterable {
    case celsius
    case fahrenheit

    var isFahrenheit: Bool { self == .fahrenheit }
}

/// The weather half of the shared config. Mirrors `Weather` in src/domain/types.ts.
///
/// Everything here is optional-with-a-default on the way in, because this
/// struct decodes payloads written before it existed. See `init(from:)`.
struct WeatherSettings: Codable, Equatable {
    /// Whether the user wants the weather widget to show anything at all.
    var enabled: Bool
    /// Nil until a city is picked. The two coordinates are only ever written
    /// together; a lone latitude is not a location.
    var latitude: Double?
    var longitude: Double?
    /// The label the user chose in the app, kept verbatim. Not localized here:
    /// Apple's city search already returned it in the phone's language.
    var placeName: String
    var unit: TemperatureUnit

    /// Deliberately has NO city, and nothing anywhere supplies one. A forecast
    /// for a place the user never chose is worse than a widget that says it
    /// needs configuring, and the widget says so until they pick a city in the
    /// app. That includes a build whose App Group does not share: the widget
    /// then reads no config, and asks for a city rather than guessing one.
    static let `default` = WeatherSettings(
        enabled: true,
        latitude: nil,
        longitude: nil,
        placeName: "",
        unit: .celsius
    )

    init(
        enabled: Bool = true,
        latitude: Double? = nil,
        longitude: Double? = nil,
        placeName: String = "",
        unit: TemperatureUnit = .celsius
    ) {
        self.enabled = enabled
        self.latitude = latitude
        self.longitude = longitude
        self.placeName = placeName
        self.unit = unit
    }

    /// Per-field resilience, and `try?` rather than `decodeIfPresent` on every
    /// one of them.
    ///
    /// `decodeIfPresent` returns nil only for an ABSENT or NULL key. It THROWS
    /// on a value of the wrong type, and on a raw value no enum case matches —
    /// so the day `TemperatureUnit` gains a case that an older build has never
    /// heard of, `decodeIfPresent(TemperatureUnit.self, ...)` throws
    /// `dataCorrupted` and takes this whole struct with it. `try?` turns each
    /// of those into "use the default for this one field".
    ///
    /// `LauncherConfig` wraps this decode in a `try?` of its own, so even a
    /// total failure here costs only the weather settings and never the app
    /// list. This init is the second line of that defence, not the first.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? true
        latitude = try? c.decode(Double.self, forKey: .latitude)
        longitude = try? c.decode(Double.self, forKey: .longitude)
        placeName = (try? c.decode(String.self, forKey: .placeName)) ?? ""
        unit = (try? c.decode(TemperatureUnit.self, forKey: .unit)) ?? .celsius
    }

    /// The location to fetch, or nil when there is nothing to fetch.
    ///
    /// One accessor rather than three checks scattered through the provider:
    /// "weather is on AND a city was picked" is a single question, and every
    /// caller asks it the same way.
    var place: (latitude: Double, longitude: Double, name: String)? {
        guard enabled, let latitude, let longitude else { return nil }
        return (latitude: latitude, longitude: longitude, name: placeName)
    }
}

/// Why the weather widget draws no strip, which decides what its label says.
/// Three different situations, and a label that blurred them once told a user
/// with weather switched off to "set your city".
enum WeatherAbsence: Equatable {
    /// Switched off in the app.
    case off
    /// On, with no city chosen yet.
    case noCity
    /// A city is chosen, and nothing drawable for it has arrived yet.
    case unavailable
}

extension WeatherSettings {
    var absence: WeatherAbsence {
        if !enabled { return .off }
        return place == nil ? .noCity : .unavailable
    }

    /// The cached forecast the widget may draw under these settings, or nil.
    ///
    /// Only a forecast for the chosen place. The strip never prints a city
    /// name, so a cache for the city the user just left would be read as the
    /// new one's week, for as long as fetching keeps failing. Better to say
    /// the forecast is unavailable. Off, or no city, draws nothing at all.
    func drawable(_ cached: WeatherSnapshot?) -> WeatherSnapshot? {
        guard let place, let cached,
              cached.covers(latitude: place.latitude, longitude: place.longitude)
        else { return nil }
        return cached
    }
}
