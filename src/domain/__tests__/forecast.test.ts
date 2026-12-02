import { readFileSync } from 'fs';
import { join } from 'path';

import {
  bucketFor,
  columnCelsius,
  displayTemperature,
  parseForecast,
  previewRequest,
  SYMBOLS,
  utcOffsetOfMidnight,
  weekdayLabel,
  WEATHERKIT_BUCKETS,
  WEATHERKIT_CONDITIONS,
  type Forecast,
} from '../forecast';

/**
 * The preview on /weather draws WeatherKit's answer with this table, and the
 * widget on the home screen draws the same answer with its Swift twin. A drift
 * is the preview showing rain over a day the widget beside it calls clear, so
 * both tables are read from source and held to each other here.
 */
const swift = readFileSync(
  join(__dirname, '..', '..', '..', 'ios', 'SimplePhoneWidget', 'WeatherCondition.swift'),
  'utf8'
);

/**
 * `case "a", "b": self = .x` lines, from `init(weatherKit:)` only. Anchored to
 * the switch's indentation, so the doc comment's own example is not a row.
 */
const swiftBuckets: Record<string, string> = Object.fromEntries(
  Array.from(swift.matchAll(/^ {8}case ((?:"\w+"(?:, )?)+): self = \.(\w+)$/gm)).flatMap((match) =>
    Array.from((match[1] ?? '').matchAll(/"(\w+)"/g), (name) => [name[1] ?? '', match[2] ?? ''])
  )
);

/** `case .x: return "symbol"` lines, from `symbolName`. */
const swiftSymbols: Record<string, string> = Object.fromEntries(
  Array.from(swift.matchAll(/case \.(\w+): return "([^"]+)"/g), (match) => [match[1] ?? '', match[2] ?? ''])
);

/** The enum's own cases, `case clear` on a line by itself. */
const swiftCases = Array.from(swift.matchAll(/^ {4}case (\w+)$/gm), (match) => match[1]);

describe('the WeatherKit table', () => {
  it('lists the 34 conditions the SDK declares, once each', () => {
    expect(WEATHERKIT_CONDITIONS).toHaveLength(34);
    expect(new Set(WEATHERKIT_CONDITIONS).size).toBe(34);
  });

  it('buckets every condition exactly as the widget does', () => {
    expect(swiftBuckets).toEqual(WEATHERKIT_BUCKETS);
  });

  it('lets anything else fall to cloudy on both sides', () => {
    expect(swift).toMatch(/default: self = \.cloudy/);
    expect(bucketFor('volcanicAsh')).toBe('cloudy');
    expect(bucketFor('')).toBe('cloudy');
  });

  /** The REST API's spelling, and a key every object inherits. */
  it('does not mistake a near miss for a condition', () => {
    expect(bucketFor('MostlyClear')).toBe('cloudy');
    expect(bucketFor('toString')).toBe('cloudy');
    expect(bucketFor('__proto__')).toBe('cloudy');
  });

  it('draws every bucket with the glyph the widget draws', () => {
    expect(swiftSymbols).toEqual(SYMBOLS);
    expect(swiftCases.sort()).toEqual(Object.keys(SYMBOLS).sort());
  });
});

const day = (startMs: number, condition: unknown, highC: unknown, lowC: unknown = 10) => ({
  startMs,
  condition,
  highC,
  lowC,
});

describe('parseForecast', () => {
  it('reads the module answer', () => {
    const forecast = parseForecast(
      JSON.stringify({
        currentC: 21.4,
        currentCondition: 'rain',
        days: [day(1_000, 'mostlyClear', 25.2), day(87_400_000, 'hail', 19)],
      })
    );
    expect(forecast).toEqual({
      currentC: 21.4,
      days: [
        { start: new Date(1_000), bucket: 'clear', highC: 25.2, lowC: 10 },
        { start: new Date(87_400_000), bucket: 'thunderstormHail', highC: 19, lowC: 10 },
      ],
    });
  });

  it.each([
    ['not JSON', 'offline'],
    ['an empty body', ''],
    ['null', 'null'],
    ['no days', '{"currentC":20}'],
    ['days that are not a list', '{"days":{}}'],
    ['no usable day', JSON.stringify({ days: [day(0, 'clear', 'hot')] })],
    ['an empty list', '{"days":[]}'],
  ])('is null for %s, so the card says it failed', (_case, json) => {
    expect(parseForecast(json)).toBeNull();
  });

  it('drops one bad day and keeps the rest', () => {
    const forecast = parseForecast(
      JSON.stringify({
        days: [day(0, 'clear', null), 'x', day(86_400_000, 'rain', 18), { startMs: 'today' }],
      })
    );
    expect(forecast?.days.map((d) => d.bucket)).toEqual(['rain']);
  });

  it('puts the days in order', () => {
    const forecast = parseForecast(
      JSON.stringify({ days: [day(3, 'rain', 3), day(1, 'clear', 1), day(2, 'snow', 2)] })
    );
    expect(forecast?.days.map((d) => d.highC)).toEqual([1, 2, 3]);
  });

  it('reads a missing or broken current reading as none', () => {
    expect(parseForecast(JSON.stringify({ days: [day(0, 'clear', 20)] }))?.currentC).toBeNull();
    expect(parseForecast(JSON.stringify({ currentC: '21', days: [day(0, 'clear', 20)] }))?.currentC).toBeNull();
  });

  it('draws a condition it cannot read as cloudy', () => {
    expect(parseForecast(JSON.stringify({ days: [day(0, 42, 20)] }))?.days[0]?.bucket).toBe('cloudy');
  });
});

describe('displayTemperature', () => {
  /** Swift's `rounded()`: halves go away from zero, on both sides. */
  it.each([
    [2.5, 3],
    [-2.5, -3],
    [2.4, 2],
    [-2.6, -3],
  ])('rounds %d to %d, as the widget does', (celsius, shown) => {
    expect(displayTemperature(celsius, 'celsius')).toBe(shown);
  });

  it('never prints a minus zero', () => {
    expect(`${displayTemperature(-0.4, 'celsius')}°`).toBe('0°');
  });

  it.each([
    [0, 32],
    [100, 212],
    [-40, -40],
    [21.4, 71],
  ])('converts %d C to %d F', (celsius, fahrenheit) => {
    expect(displayTemperature(celsius, 'fahrenheit')).toBe(fahrenheit);
  });
});

describe('columnCelsius', () => {
  const forecast: Forecast = {
    currentC: 18.6,
    days: [
      { start: new Date(0), bucket: 'clear', highC: 27, lowC: 15 },
      { start: new Date(86_400_000), bucket: 'rain', highC: 22, lowC: 14 },
    ],
  };

  it('shows the current reading in the first column, as the widget does', () => {
    expect(columnCelsius(forecast, 0)).toBe(18.6);
  });

  it('shows the high everywhere else', () => {
    expect(columnCelsius(forecast, 1)).toBe(22);
  });

  it('falls back to the high when there is no current reading', () => {
    expect(columnCelsius({ ...forecast, currentC: null }, 0)).toBe(27);
  });
});

describe('previewRequest', () => {
  const joinville = { enabled: true, latitude: -26.3, longitude: -48.85, placeName: 'Joinville', unit: 'celsius' } as const;

  it('asks about the chosen place', () => {
    expect(previewRequest(joinville)).toEqual({ key: '-26.3,-48.85', latitude: -26.3, longitude: -48.85 });
  });

  /** The privacy answer says so: weather off sends WeatherKit nothing. */
  it('asks nothing while weather is off', () => {
    expect(previewRequest({ ...joinville, enabled: false })).toBeNull();
  });

  it('asks nothing before a city is chosen', () => {
    expect(previewRequest({ ...joinville, latitude: null, longitude: null, placeName: '' })).toBeNull();
  });

  it('does not ask again for a change of unit', () => {
    expect(previewRequest({ ...joinville, unit: 'fahrenheit' })?.key).toBe(previewRequest(joinville)?.key);
  });
});

/**
 * The widget reads the zone WeatherKit cut its days in off the days
 * themselves, and the preview must read the same one, or the two label the
 * same column with different weekdays. These are the Swift suite's cases
 * (scripts/weather-tests.swift), with each zone's midnight of 2026-12-02, a
 * Wednesday, written out in UTC.
 */
describe('utcOffsetOfMidnight, twin of the widget', () => {
  const H = 3600;
  const saoPaulo = -3 * H;
  const midnight = {
    saoPaulo: Date.UTC(2026, 11, 2, 3),
    tokyo: Date.UTC(2026, 11, 1, 15),
    kolkata: Date.UTC(2026, 11, 1, 18, 30),
    kathmandu: Date.UTC(2026, 11, 1, 18, 15),
    honolulu: Date.UTC(2026, 11, 2, 10),
    auckland: Date.UTC(2026, 11, 1, 11),
    apia: Date.UTC(2026, 11, 1, 11),
  };

  it.each([
    ["the phone's own city", midnight.saoPaulo, -48.85, saoPaulo, saoPaulo],
    ['Tokyo fetched from Brazil, if the days were cut in Brazil', midnight.saoPaulo, 139.69, saoPaulo, saoPaulo],
    ['Tokyo', midnight.tokyo, 139.69, saoPaulo, 9 * H],
    ['half-hour zones', midnight.kolkata, 77.2, saoPaulo, 19_800],
    ['quarter-hour zones', midnight.kathmandu, 85.3, saoPaulo, 20_700],
    ['Honolulu', midnight.honolulu, -157.8, saoPaulo, -10 * H],
    ['Auckland from abroad, by its longitude', midnight.auckland, 174.76, saoPaulo, 13 * H],
    ['Auckland at home', midnight.auckland, 174.76, 13 * H, 13 * H],
    ['Samoa at home, where the longitude alone would say -11', midnight.apia, -171.76, 13 * H, 13 * H],
  ])('%s', (_case, startMs, longitude, device, expected) => {
    expect(utcOffsetOfMidnight(startMs, longitude, device)).toBe(expected);
  });

  it.each([
    ['São Paulo', midnight.saoPaulo, saoPaulo],
    ['Tokyo', midnight.tokyo, 9 * H],
    ['Honolulu', midnight.honolulu, -10 * H],
    ['Auckland', midnight.auckland, 13 * H],
  ])('labels %s on its own Wednesday, whatever zone runs the test', (_city, startMs, offset) => {
    expect(weekdayLabel(startMs, offset, 'en')).toBe('wed');
  });
});
