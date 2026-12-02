/**
 * Typed facade over the local Swift module in `ios/LauncherNativeModule.swift`.
 *
 * Why this exists at all. While this project was still on CNG it could have used
 * `ExtensionStorage` from `@bacons/apple-targets`, which almost does the same
 * job. (That package is no longer a dependency — see "This is a bare project"
 * in the README — but the reasoning is what keeps this module hand-written, so
 * it is worth stating.) Three reasons:
 *
 *  1. `ExtensionStorage.setObject` round-trips the value through object
 *     bridging / JSONSerialization, which can hand Swift the number 1 where JS
 *     had `true`. Swift's `decodeIfPresent(Bool.self, ...)` THROWS
 *     `typeMismatch` on a number — it returns nil only for absent or null keys
 *     — so the throw escapes `Theme.init(from:)`, gets swallowed by `try?` in
 *     `ConfigStore.load()`, and the ENTIRE config silently resets to defaults.
 *     Every app the user added disappears with no error anywhere. Passing a
 *     string across the boundary makes that class of bug impossible: JS owns
 *     the exact bytes, JSONDecoder reads exactly those bytes.
 *  2. It cannot read the legacy value. The original Swift app wrote
 *     `launcher_config` as `Data`; our reader tries `data(forKey:)` first and
 *     `string(forKey:)` second, so an existing install upgrades in place.
 *  3. It has no font resolver. `UIFontDescriptor.withDesign` is the only
 *     public way to turn SwiftUI's `Font.Design` into a family name React
 *     Native can render, and nothing off the shelf exposes it.
 *
 * Every function that reads or writes local state is declared with Expo's
 * `Function` (not `AsyncFunction`), so they are installed as synchronous JSI
 * functions and return values directly. The store can therefore load the
 * config during render, matching the old synchronous `LauncherStore.init` ->
 * `ConfigStore.load()`.
 *
 * The four that touch the network (WeatherKit and Apple Maps) are the
 * exception: `AsyncFunction`, a Promise here, off the JS thread there. They
 * answer in JSON strings too, which the pure parsers in `src/domain/` read.
 */
import { requireNativeModule } from 'expo';

export interface LauncherNativeModule {
  /** App Group whose UserDefaults suite the app and the widget share. */
  readonly appGroupId: string;
  /** UserDefaults key holding the config JSON. */
  readonly configKey: string;

  /** Raw config JSON, or null when nothing has ever been written. */
  readConfigJSON(): string | null;

  /**
   * Persists the config JSON verbatim.
   *
   * Always pass `JSON.stringify(config)`. Never introduce an overload that
   * takes an object: see reason 1 in the header.
   */
  writeConfigJSON(json: string): void;

  /**
   * Phrase counters as raw JSON, `{"counts":{"<phrase>":<int>},"current":"..."}`,
   * or null before the first backgrounding of a fresh install.
   *
   * Read only, by design. `QuoteScreen.swift` in the app target is the sole
   * writer of that key, the mirror of `launcher_config`, whose sole writer is
   * this side. Do not add a write: it would put a second writer on the JS
   * thread against increments that happen on the main thread.
   */
  readQuoteStatsJSON(): string | null;

  /** Invalidates the widget's timeline so WidgetKit re-renders it. */
  reloadWidget(): void;

  /**
   * Concrete font family for a SwiftUI font design name
   * (`monospaced` | `rounded` | `serif`), or null for `system` and for
   * anything unrecognised, meaning "use React Native's default".
   */
  resolvedFontFamily(design: string): string | null;

  /**
   * The phone's top language preference as a BCP-47 tag ('pt-BR', 'en-US',
   * 'es-419'), or 'en' when the list is somehow empty.
   *
   * Read ONCE, on first run, to seed `config.language`. The stored value is a
   * concrete tag from then on, so changing the phone's language later does not
   * silently rewrite the phrase catalog of someone who chose the other one.
   */
  preferredLanguage(): string;

  /**
   * Whether the phone's region measures in metric, which for this app means
   * Celsius. False only for the United States.
   *
   * Also read once, to seed `weather.unit`.
   */
  prefersMetric(): boolean;

  /**
   * WeatherKit's current reading and daily forecast for a place, as JSON:
   * `{"currentC":21.4,"currentCondition":"rain","days":[{"startMs":...,
   * "condition":"mostlyClear","highC":25.1,"lowC":15.2}]}`. Celsius, raw
   * WeatherKit condition names. Rejects on any failure, offline included.
   * Parse with `parseForecast`.
   */
  fetchForecastJSON(latitude: number, longitude: number): Promise<string>;

  /**
   * The Apple Weather mark and legal link, cached on disk:
   * `{"legalPageURL":"https://...","markLight":"file://..."|null,
   * "markDark":...,"markAspectRatio":4.3|null}`. Never rejects. Parse with
   * `parseAttribution`.
   */
  weatherAttributionJSON(): Promise<string>;

  /**
   * Candidate places from Apple Maps for a typed name, as JSON:
   * `{"status":"ok","places":[{"id":"1","title":"Joinville - SC","subtitle":"Brasil"}]}`
   * or `{"status":"failed"}`. Never rejects.
   */
  searchPlacesJSON(query: string): Promise<string>;

  /**
   * Coordinates for one candidate, by the id a search returned:
   * `{"status":"ok","place":{"name":"Joinville","latitude":-26.3,"longitude":-48.8}}`
   * or `{"status":"failed"}`. Never rejects.
   */
  resolvePlaceJSON(id: string): Promise<string>;
}

export const LauncherNative = requireNativeModule<LauncherNativeModule>('LauncherNative');

export default LauncherNative;
