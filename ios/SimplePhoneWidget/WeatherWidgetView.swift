import SwiftUI
import WidgetKit

/// Five columns, one line, no colour.
///
/// The whole layout is one `HStack` of equal fractions. Nothing here is sized
/// in absolute points except the type, so when the midnight entry drops the
/// first column the remaining four redistribute on their own.
struct WeatherWidgetView: View {
    let entry: WeatherEntry

    private var theme: Theme { entry.theme }

    var body: some View {
        content
            .containerBackground(for: .widget) { theme.backgroundColor }
            // A new HOST on the existing scheme. `RelayRoute.payload(from:)` in
            // the app requires host == "open" and returns nil for anything else, so
            // this URL falls straight through to Expo Router and lands on the
            // /weather screen instead of being treated as an app to launch.
            .widgetURL(DeepLink.weatherURL)
    }

    @ViewBuilder
    private var content: some View {
        if let snapshot = entry.snapshot, !snapshot.days(from: entry.date).isEmpty {
            strip(snapshot: snapshot)
        } else {
            emptyLabel
        }
    }

    private func strip(snapshot: WeatherSnapshot) -> some View {
        let metrics = ColumnMetrics.forSize(theme.size)
        let days = Array(snapshot.days(from: entry.date).prefix(5))
        // Built once for the whole strip. A `DateFormatter` is expensive to
        // construct and this one is identical for all five columns.
        let formatter = Self.weekdayFormatter(language: entry.language, timeZone: snapshot.timeZone)

        return VStack(spacing: 4) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(days.indices, id: \.self) { index in
                    column(
                        day: days[index],
                        isToday: index == 0,
                        snapshot: snapshot,
                        metrics: metrics,
                        formatter: formatter)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !entry.isSample {
                attribution
            }
        }
        // `contentMarginsDisabled()` means the system adds none, so these are
        // the widget's only margins. Less at the bottom, where the mark sits.
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    /// The Apple Weather mark, which WeatherKit's terms require wherever its
    /// data is shown, the widget included. A review has rejected an app that
    /// carried it only on a credits screen.
    ///
    /// The text form, not the downloaded image: it takes the theme's colour on
    /// either background with no asset to cache, and the Apple logo is the
    /// system font's U+F8FF, so it renders only on Apple platforms, which is
    /// the only place this runs.
    ///
    /// In the app's language, because Apple's own mark is: the image
    /// WeatherKit serves a pt-BR phone reads " Tempo", the Weather app's name
    /// there. See `attributionName(language:)`.
    ///
    /// The legal link the terms ask for beside it cannot live here, because a
    /// widget cannot open a web page, only its app. The whole widget opens the
    /// Weather screen, which carries the link under its own mark.
    ///
    /// 10pt and one line, sized against the smallest medium widget iOS 17 runs
    /// on (the SE's, 148pt tall): the extra-large strip plus this line is 141.
    private var attribution: some View {
        let name = Self.attributionName(language: entry.language)
        // `verbatim`, so the build does not extract a trademark into the
        // string catalog as something to translate.
        return Text(verbatim: "\u{F8FF} \(name)")
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(theme.textColor.opacity(0.45))
            .lineLimit(1)
            .accessibilityLabel(Text(verbatim: "Apple \(name)"))
    }

    /// The Weather app's name as Apple spells it in each language, which is
    /// the word in Apple's localized mark. Chosen by primary subtag, like
    /// `emptyMessage`. TWIN: `APPLE_WEATHER_NAMES` in src/domain/attribution.ts,
    /// which the Weather screen draws when it has no image, and which
    /// attribution.test.ts holds to this switch.
    private static func attributionName(language: String) -> String {
        switch language.lowercased().prefix(2) {
        case "pt": return "Tempo"
        case "es": return "Tiempo"
        case "ja": return "天気"
        default: return "Weather"
        }
    }

    private func column(
        day: WeatherDay,
        isToday: Bool,
        snapshot: WeatherSnapshot,
        metrics: ColumnMetrics,
        formatter: DateFormatter
    ) -> some View {
        VStack(spacing: metrics.spacing) {
            Text(weekday(for: day.date, formatter: formatter))
                .font(theme.font.font(size: metrics.weekday))
                .foregroundStyle(theme.textColor.opacity(0.55))

            Image(systemName: day.condition.symbolName)
                // EXPLICIT, and not a default worth trusting: several of these
                // symbols ship a multicolour variant, and a yellow sun is the
                // one thing this product cannot have.
                .symbolRenderingMode(.monochrome)
                // SF Symbols take a weight but not a `Font.Design`, so the
                // user's font choice reaches the text and never the glyphs.
                // `.light` is what matches the thin outline drawing.
                .font(.system(size: metrics.symbol, weight: .light))
                .foregroundStyle(theme.textColor)
                // Every column gets the same glyph box, so the temperatures
                // below share one baseline no matter which symbol landed here.
                // See `ColumnMetrics.symbolBox`.
                .frame(height: metrics.symbolBox)

            Text(temperature(for: day, isToday: isToday, snapshot: snapshot))
                .font(theme.font.font(size: metrics.temperature))
                // Even under a monospaced design: serif and rounded have
                // proportional digits, and without this the whole strip shifts
                // sideways as values cross from 9 to 21.
                .monospacedDigit()
                .foregroundStyle(theme.textColor)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity)
    }

    private var emptyLabel: some View {
        // Not `LauncherRowLabel`: that type is the launcher's row, sized from
        // `theme.widgetPointSize`, and borrowing it here would tie two
        // unrelated layouts together.
        Text(Self.emptyMessage(language: entry.language, absence: entry.absence))
            .font(theme.font.font(size: 15))
            .foregroundStyle(theme.textColor.opacity(0.55))
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The abbreviated weekday, in the language the config chose.
    ///
    /// `setLocalizedDateFormatFromTemplate` rather than `dateFormat = "EEE"`,
    /// because CLDR abbreviations are not all three letters: pt-BR yields
    /// "qui." with the period, which is what the reference screenshot shows and
    /// what a Brazilian reader expects.
    ///
    /// The locale is set EXPLICITLY from `entry.language` and never left to
    /// default. A widget extension's default locale is the device's, so the
    /// default would give Portuguese weekdays to someone who deliberately put
    /// the app in English.
    private static func weekdayFormatter(language: String, timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language)
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE")
        return formatter
    }

    /// Lowercased with the same locale that produced it — Turkish dotted I is
    /// the reason `lowercased()` alone is not good enough. Lowercase because
    /// that is TSP's voice: the bundled rows are "mensagens", "ajustes".
    private func weekday(for date: Date, formatter: DateFormatter) -> String {
        formatter.string(from: date).lowercased(with: formatter.locale)
    }

    /// The day's high, except for today, where the CURRENT reading is the
    /// number anyone actually wants — but only while it still belongs to the
    /// day on screen. The icon stays the day's shape either way, because the
    /// column is a day.
    ///
    /// A bare degree sign and no `MeasurementFormatter`: that would append the
    /// unit and, in some locales, a non-breaking space before it, which is
    /// three glyphs a 65pt column does not have.
    ///
    /// `Int(value.rounded())` and not `String(format: "%.0f")`, which prints
    /// "-0" for anything between -0.5 and 0.
    private func temperature(for day: WeatherDay, isToday: Bool, snapshot: WeatherSnapshot) -> String {
        var celsius = day.highC
        if isToday, snapshot.currentIsValid(at: entry.date), let current = snapshot.currentC {
            celsius = current
        }

        let value = entry.unit.isFahrenheit ? celsius * 9 / 5 + 32 : celsius
        return "\(Int(value.rounded()))°"
    }

    /// Chosen by PRIMARY SUBTAG rather than by exact tag, so "pt-BR", "pt-PT"
    /// and a bare "pt" all read Portuguese, and "es-419" and "es-ES" both read
    /// Spanish. Everything else, including a tag this build has never seen,
    /// reads English.
    ///
    /// `prefix(2)` and not `hasPrefix` because the stored tag can arrive
    /// underscored: Swift spells regions with one in `Locale.identifier`
    /// ("pt_BR"), which is exactly what `LauncherConfig.default` seeds
    /// `language` from. Taking the first two characters is blind to the
    /// separator, so both spellings land on the same case.
    ///
    /// These strings are hardcoded Swift while every other string in the
    /// product moved to a shared catalog, and that is not an oversight: a
    /// widget extension's `Bundle.main` is the .appex, so this process cannot
    /// see the app bundle's quotes.json and has nothing to share. "TSP" is the
    /// brand and is the same in all four.
    ///
    /// One label per `WeatherAbsence`: off, no city, and a city with no
    /// forecast yet are three different things to do about it.
    private static func emptyMessage(language: String, absence: WeatherAbsence) -> String {
        let code = language.lowercased().prefix(2)
        switch absence {
        case .off:
            switch code {
            case "pt": return "clima desligado no TSP"
            case "es": return "clima desactivado en TSP"
            case "ja": return "TSPで天気はオフ"
            default: return "weather is off in TSP"
            }
        case .noCity:
            switch code {
            case "pt": return "defina sua cidade no TSP"
            case "es": return "define tu ciudad en TSP"
            case "ja": return "TSPで都市を設定"
            default: return "set your city in TSP"
            }
        case .unavailable:
            switch code {
            case "pt": return "previsão indisponível"
            case "es": return "pronóstico no disponible"
            case "ja": return "予報を取得できません"
            default: return "forecast unavailable"
            }
        }
    }
}

/// The strip's OWN type scale, deliberately not `theme.widgetFont`.
///
/// The launcher's table runs 20/28/36/44, sized for one line across the whole
/// widget. A column here is about 65pt wide and carries three stacked elements,
/// so 44pt would obliterate it. Same user preference, different budget.
private struct ColumnMetrics {
    let weekday: CGFloat
    let symbol: CGFloat
    let temperature: CGFloat
    let spacing: CGFloat

    /// A UNIFORM BOX for the glyph, and the whole reason the strip lines up.
    ///
    /// SF Symbols do not share a bounding box. `cloud.bolt.rain` is visibly
    /// taller than `cloud.sun.rain`, and `sun.max` shorter than both, so a
    /// column that lets the image size itself pushes its temperature to a
    /// different baseline than the column beside it. Five columns, five
    /// baselines — which is what "não tá alinhado, tá estranho" looks like.
    ///
    /// Only the SYMBOL needs pinning: the weekday and the temperature are text
    /// at a fixed size, so they align on their own once the row above them
    /// stops changing height.
    ///
    /// 1.35x is measured, not chosen: the tallest symbol in the condition set
    /// (`cloud.bolt.rain`) occupies about 1.3x its point size, and the extra
    /// 0.05 keeps it off the edge of the box at every text size.
    var symbolBox: CGFloat { (symbol * 1.35).rounded() }

    static func forSize(_ size: TextSize) -> ColumnMetrics {
        switch size {
        // Sized against Apple's own Weather widget sitting directly above ours
        // on the user's home screen, which is the only comparison that matters.
        // The first pass was measured from a systemMedium in isolation and read
        // as timid next to it.
        case .small: return ColumnMetrics(weekday: 13, symbol: 24, temperature: 17, spacing: 7)
        case .medium: return ColumnMetrics(weekday: 15, symbol: 28, temperature: 19, spacing: 8)
        case .large: return ColumnMetrics(weekday: 16, symbol: 31, temperature: 21, spacing: 9)
        case .extraLarge: return ColumnMetrics(weekday: 18, symbol: 35, temperature: 24, spacing: 10)
        }
    }
}
