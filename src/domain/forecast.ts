/**
 * The in-app forecast preview's data: what the native module's WeatherKit
 * answer means, and how the card draws it.
 *
 * TWIN FILE. `WEATHERKIT_BUCKETS` and `SYMBOLS` mirror `WeatherCondition` in
 * ios/SimplePhoneWidget/WeatherCondition.swift, which the widget draws by. The
 * widget is the reference, and src/domain/__tests__/forecast.test.ts reads the
 * Swift file and holds the two to each other.
 */

import type { SymbolViewProps } from 'expo-symbols';

import type { TemperatureUnit, Weather } from './types';

/**
 * Every condition WeatherKit reports, as `WeatherCondition.rawValue` spells it
 * in Swift: the case name. Copied from the iOS 27.2 SDK's WeatherKit
 * interface. The REST API spells them capitalised ('MostlyClear'); that is not
 * what the native module sends.
 */
export const WEATHERKIT_CONDITIONS = [
  'blizzard',
  'blowingDust',
  'blowingSnow',
  'breezy',
  'clear',
  'cloudy',
  'drizzle',
  'flurries',
  'foggy',
  'freezingDrizzle',
  'freezingRain',
  'frigid',
  'hail',
  'haze',
  'heavyRain',
  'heavySnow',
  'hot',
  'hurricane',
  'isolatedThunderstorms',
  'mostlyClear',
  'mostlyCloudy',
  'partlyCloudy',
  'rain',
  'scatteredThunderstorms',
  'sleet',
  'smoky',
  'snow',
  'strongStorms',
  'sunFlurries',
  'sunShowers',
  'thunderstorms',
  'tropicalStorm',
  'windy',
  'wintryMix',
] as const;

export type WeatherKitCondition = (typeof WEATHERKIT_CONDITIONS)[number];

/** The widget's buckets, `WeatherCondition`'s cases in Swift. */
export type WeatherBucket =
  | 'clear'
  | 'partlyCloudy'
  | 'cloudy'
  | 'fog'
  | 'drizzle'
  | 'sleet'
  | 'rain'
  | 'heavyRain'
  | 'rainShowers'
  | 'snow'
  | 'snowGrains'
  | 'thunderstorm'
  | 'thunderstormHail';

/**
 * A `Record` over the whole union, so a condition added to the list above and
 * forgotten here is a compile error rather than a cloud.
 */
export const WEATHERKIT_BUCKETS: Record<WeatherKitCondition, WeatherBucket> = {
  clear: 'clear',
  mostlyClear: 'clear',
  hot: 'clear',
  partlyCloudy: 'partlyCloudy',
  mostlyCloudy: 'cloudy',
  cloudy: 'cloudy',
  breezy: 'cloudy',
  windy: 'cloudy',
  frigid: 'cloudy',
  foggy: 'fog',
  haze: 'fog',
  smoky: 'fog',
  blowingDust: 'fog',
  drizzle: 'drizzle',
  freezingDrizzle: 'sleet',
  freezingRain: 'sleet',
  sleet: 'sleet',
  wintryMix: 'sleet',
  rain: 'rain',
  heavyRain: 'heavyRain',
  tropicalStorm: 'heavyRain',
  hurricane: 'heavyRain',
  sunShowers: 'rainShowers',
  snow: 'snow',
  heavySnow: 'snow',
  blizzard: 'snow',
  blowingSnow: 'snow',
  flurries: 'snowGrains',
  sunFlurries: 'snowGrains',
  isolatedThunderstorms: 'thunderstorm',
  scatteredThunderstorms: 'thunderstorm',
  thunderstorms: 'thunderstorm',
  strongStorms: 'thunderstorm',
  hail: 'thunderstormHail',
};

/** Outline glyphs, never `.fill`. See `symbolName` in the Swift twin. */
export const SYMBOLS: Record<WeatherBucket, SymbolViewProps['name']> = {
  clear: 'sun.max',
  partlyCloudy: 'cloud.sun',
  cloudy: 'cloud',
  fog: 'cloud.fog',
  drizzle: 'cloud.drizzle',
  sleet: 'cloud.sleet',
  rain: 'cloud.rain',
  heavyRain: 'cloud.heavyrain',
  rainShowers: 'cloud.sun.rain',
  snow: 'cloud.snow',
  snowGrains: 'snowflake',
  thunderstorm: 'cloud.bolt.rain',
  thunderstormHail: 'cloud.hail',
};

/**
 * What the in-app preview asks WeatherKit about, or null for nothing. The
 * place alone: unit and language are applied to an answer already in hand.
 * Weather switched off asks nothing, as the widget asks nothing then, and the
 * privacy answer in docs/app-store.md depends on it.
 */
export function previewRequest(weather: Weather): { key: string; latitude: number; longitude: number } | null {
  const { enabled, latitude, longitude } = weather;
  if (!enabled || latitude === null || longitude === null) return null;
  return { key: `${latitude},${longitude}`, latitude, longitude };
}

/** Anything WeatherKit adds later is cloudy, which claims nothing. */
export function bucketFor(condition: string): WeatherBucket {
  // An own-property check, so 'toString' is a cloud and not a function.
  return Object.prototype.hasOwnProperty.call(WEATHERKIT_BUCKETS, condition)
    ? WEATHERKIT_BUCKETS[condition as WeatherKitCondition]
    : 'cloudy';
}

export interface ForecastDay {
  /** The midnight that starts the day, as WeatherKit cut it. */
  start: Date;
  bucket: WeatherBucket;
  highC: number;
  lowC: number;
}

export interface Forecast {
  /** Null when WeatherKit had no current reading. Celsius. */
  currentC: number | null;
  days: ForecastDay[];
}

const isFiniteNumber = (value: unknown): value is number =>
  typeof value === 'number' && Number.isFinite(value);

/**
 * The native module's answer, or null when it is not one. Never throws.
 *
 * One unusable day drops itself rather than the whole strip, and a forecast
 * with no usable day at all is null, so the card says it failed instead of
 * drawing an empty row.
 */
export function parseForecast(json: string): Forecast | null {
  let payload: unknown;
  try {
    payload = JSON.parse(json);
  } catch {
    return null;
  }
  if (typeof payload !== 'object' || payload === null) return null;
  const { currentC, days } = payload as { currentC?: unknown; days?: unknown };
  if (!Array.isArray(days)) return null;

  const parsed: ForecastDay[] = [];
  for (const entry of days) {
    if (typeof entry !== 'object' || entry === null) continue;
    const { startMs, condition, highC, lowC } = entry as Record<string, unknown>;
    if (!isFiniteNumber(startMs) || !isFiniteNumber(highC) || !isFiniteNumber(lowC)) continue;
    parsed.push({
      start: new Date(startMs),
      bucket: bucketFor(typeof condition === 'string' ? condition : ''),
      highC,
      lowC,
    });
  }
  if (parsed.length === 0) return null;
  parsed.sort((a, b) => a.start.getTime() - b.start.getTime());

  return { currentC: isFiniteNumber(currentC) ? currentC : null, days: parsed };
}

const HOUR = 3600;
const DAY = 24 * HOUR;

/**
 * The offset from UTC, in seconds, under which `startMs` is a midnight.
 *
 * TWIN of `WeatherSnapshot.utcOffset(ofMidnight:longitude:device:)` in
 * ios/SimplePhoneWidget/WeatherSnapshot.swift, which explains the rule:
 * WeatherKit returns no time zone, so the zone its days were cut in is read
 * off the days. A midnight pins the offset modulo a day; the device's own
 * offset wins the tie, else the one nearer the place's solar time. The cases
 * in forecast.test.ts are the Swift suite's.
 */
export function utcOffsetOfMidnight(startMs: number, longitude: number, deviceOffsetSeconds: number): number {
  const seconds = Math.round(startMs / 1000);
  const residue = (((-seconds % DAY) + DAY) % DAY) || 0;
  const candidates = [residue - DAY, residue].filter((c) => c >= -12 * HOUR && c <= 14 * HOUR);
  if (candidates.includes(deviceOffsetSeconds)) return deviceOffsetSeconds;

  // Swift's `Int(_:)` truncates, and `min(by:)` keeps the first of a tie.
  const solar = Math.trunc((longitude / 15) * HOUR);
  let best: number | undefined;
  for (const candidate of candidates) {
    if (best === undefined || Math.abs(candidate - solar) < Math.abs(best - solar)) best = candidate;
  }
  return best ?? deviceOffsetSeconds;
}

/**
 * The lowercase short weekday of the day that starts at `startMs`, in a zone
 * `offsetSeconds` from UTC, as the widget labels it.
 *
 * Noon of the day, as the widget anchors it, read as a civil date in that
 * offset, and then rebuilt as noon of the same date in the device's zone so
 * `Intl` needs no time zone option. Lowercased with the same language that
 * produced it: a bare `toLowerCase()` maps Turkish's dotted I wrongly.
 */
export function weekdayLabel(startMs: number, offsetSeconds: number, language: string): string {
  const there = new Date(startMs + (offsetSeconds + 12 * HOUR) * 1000);
  const noon = new Date(there.getUTCFullYear(), there.getUTCMonth(), there.getUTCDate(), 12);
  return new Intl.DateTimeFormat(language, { weekday: 'short' }).format(noon).toLocaleLowerCase(language);
}

/**
 * Whole degrees in the chosen unit, rounded the way the widget rounds.
 *
 * Swift's `rounded()` takes halves away from zero and `Math.round` takes them
 * up, so -2.5 would be -3 on the home screen and -2 in the preview above it.
 * The sign is lifted off first to make the two agree. A negative zero prints
 * as "0" in a template string, as `Int(-0.0)` does in Swift.
 */
export function displayTemperature(celsius: number, unit: TemperatureUnit): number {
  const value = unit === 'fahrenheit' ? (celsius * 9) / 5 + 32 : celsius;
  return Math.sign(value) * Math.round(Math.abs(value));
}

/**
 * The degrees a day's column shows: the day's high, except for the first,
 * where the current reading is the number anyone actually wants. The widget
 * does the same.
 */
export function columnCelsius(forecast: Forecast, index: number): number {
  const day = forecast.days[index];
  if (index === 0 && forecast.currentC !== null) return forecast.currentC;
  return day?.highC ?? 0;
}
