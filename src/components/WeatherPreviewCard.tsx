import { SymbolView } from 'expo-symbols';
import { useEffect, useState } from 'react';
import { Pressable, StyleSheet, Text, View } from 'react-native';

import {
  columnCelsius,
  displayTemperature,
  parseForecast,
  previewRequest,
  SYMBOLS,
  type Forecast,
} from '@/domain/forecast';
import type { AppLanguage, Theme, Weather } from '@/domain/types';
import { useStrings } from '@/i18n/useStrings';
import { fontFamilyFor } from '@/theme/fonts';
import { textColor } from '@/theme/tokens';

import { LauncherNative } from '../../modules/launcher-native';

/**
 * What the weather widget will look like, rendered in the app.
 *
 * TWIN FILE. Change this and `ios/SimplePhoneWidget/WeatherWidgetView.swift`
 * together, the same way `LauncherRowLabel.tsx` twins its Swift counterpart.
 * The compiler cannot enforce their agreement, and the widget is the one that
 * ships to the home screen, so it is the reference and this follows it.
 *
 * It asks WeatherKit itself, through the native module, rather than reading
 * the widget's cache. The cache lives under `weather_cache`, a key the widget
 * owns and writes, and a card that showed it would show whatever the widget
 * last managed to fetch instead of whether the city just chosen works.
 */

type State =
  | { status: 'off' }
  | { status: 'idle' }
  | { status: 'loading' }
  | { status: 'ok'; forecast: Forecast }
  | { status: 'failed' };

/** Five columns, as the widget draws in a systemMedium. */
const COLUMNS = 5;

/**
 * Noon of the day WeatherKit cut, so a timezone shift cannot roll the label
 * onto the wrong day, labelled in the device's zone, which is the zone
 * WeatherKit cut the days in as far as anyone has measured.
 *
 * `language` is the stored app tag. Nothing here ships weekday data: Hermes
 * delegates `Intl` to the platform ICU on iOS, so these abbreviations come
 * from Foundation, the same source the widget's SwiftUI twin reads through
 * `Locale(identifier:)`. That is also why this is the one line on this screen
 * whose output cannot be verified by reading the code.
 */
function weekdayLabel(start: Date, language: AppLanguage): string {
  const noon = new Date(start.getTime() + 12 * 60 * 60 * 1000);
  // Lowercased with the SAME language that produced it, mirroring the Swift
  // twin's `lowercased(with: formatter.locale)`. A bare `toLowerCase()` is not
  // good enough for the same reason it is not good enough there: Turkish maps a
  // dotted I differently. Lowercase because that is TSP's voice, and because
  // this card is supposed to be indistinguishable from the widget beside it.
  return new Intl.DateTimeFormat(language, { weekday: 'short' })
    .format(noon)
    .toLocaleLowerCase(language);
}

export function WeatherPreviewCard({
  weather,
  theme,
  language,
  onChooseCity,
}: {
  weather: Weather;
  theme: Theme;
  language: AppLanguage;
  /**
   * Offered under the empty card and under a failed one, so neither is a
   * dead end: whatever went wrong, picking a city is one tap away.
   */
  onChooseCity: () => void;
}) {
  const s = useStrings();
  const { enabled, unit } = weather;

  /**
   * What a finished request answered, and which request that was. The state
   * on screen is DERIVED from it rather than set at the start of the effect:
   * with no place there is nothing to fetch and the card is idle, and with a
   * place whose answer has not arrived yet it is loading. Setting either from
   * inside the effect would render every change of city twice, once with the
   * old answer and once more with the new state.
   *
   * The request is the place alone. The unit and the language are applied to
   * an answer already in hand, as the widget applies them, so switching
   * either costs no WeatherKit call.
   *
   * Switched off means off here too: see `previewRequest`.
   */
  const target = previewRequest(weather);
  const request = target?.key ?? null;
  const latitude = target?.latitude ?? null;
  const longitude = target?.longitude ?? null;
  const [answer, setAnswer] = useState<{ request: string; state: State } | null>(null);

  useEffect(() => {
    if (request === null || latitude === null || longitude === null) return;
    let cancelled = false;

    // The module gives up after ten seconds on its own, so a captive-portal
    // Wi-Fi cannot leave this card on Loading.
    LauncherNative.fetchForecastJSON(latitude, longitude)
      .then((json) => {
        if (cancelled) return;
        const forecast = parseForecast(json);
        setAnswer({
          request,
          state: forecast === null ? { status: 'failed' } : { status: 'ok', forecast },
        });
      })
      .catch(() => {
        if (!cancelled) setAnswer({ request, state: { status: 'failed' } });
      });

    return () => {
      cancelled = true;
    };
  }, [request, latitude, longitude]);

  const state: State = !enabled
    ? { status: 'off' }
    : request === null
      ? { status: 'idle' }
      : answer?.request === request
        ? answer.state
        : { status: 'loading' };

  const color = textColor(theme);
  const dim = theme.isDark ? 'rgba(235, 235, 245, 0.6)' : 'rgba(60, 60, 67, 0.6)';
  const family = fontFamilyFor(theme.font);

  return (
    <View
      style={[
        styles.card,
        {
          backgroundColor: theme.isDark ? '#000000' : '#FFFFFF',
          // The same hairline WidgetPreviewCard draws, for the same reason: the
          // fill is the widget's own background, which in dark mode is #000000
          // on a page that is rgb(1, 1, 1). Without an edge there is no card,
          // just text floating on the screen. Copied from WidgetPreviewCard
          // rather than re-picked, so the two widget mocks match by
          // construction.
          borderColor: theme.isDark ? 'rgba(255, 255, 255, 0.12)' : 'rgba(0, 0, 0, 0.12)',
        },
      ]}
    >
      {state.status === 'ok' ? (
        <View style={styles.row}>
          {state.forecast.days.slice(0, COLUMNS).map((day, index) => (
            <View key={day.start.getTime()} style={styles.column}>
              <Text style={[styles.weekday, { color: dim, fontFamily: family }]}>
                {weekdayLabel(day.start, language)}
              </Text>
              <SymbolView name={SYMBOLS[day.bucket]} size={26} tintColor={color} weight="light" />
              <Text style={[styles.temperature, { color, fontFamily: family }]}>
                {`${displayTemperature(columnCelsius(state.forecast, index), unit)}°`}
              </Text>
            </View>
          ))}
        </View>
      ) : (
        <View style={styles.empty}>
          <Text style={[styles.message, { color: dim, fontFamily: family }]}>
            {state.status === 'failed'
              ? s.weatherPreviewFailed
              : state.status === 'loading'
                ? s.commonLoading
                : state.status === 'off'
                  ? s.weatherPreviewOff
                  : s.weatherPreviewIdle}
          </Text>
          {(state.status === 'idle' || state.status === 'failed') && (
            <Pressable accessibilityRole="button" hitSlop={8} onPress={onChooseCity}>
              <Text style={[styles.action, { color, fontFamily: family }]}>
                {state.status === 'idle' ? s.weatherChooseCity : s.weatherChangeCity}
              </Text>
            </Pressable>
          )}
        </View>
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  card: {
    // 24 and a 1pt border, matching WidgetPreviewCard. The two mocks sit two
    // taps apart and any difference between them reads as one of them being
    // wrong.
    borderRadius: 24,
    borderWidth: 1,
    overflow: 'hidden',
    paddingHorizontal: 8,
    paddingVertical: 14,
    minHeight: 108,
    justifyContent: 'center',
  },
  row: {
    flexDirection: 'row',
    alignItems: 'flex-start',
  },
  column: {
    flex: 1,
    alignItems: 'center',
    gap: 7,
  },
  weekday: {
    fontSize: 13,
    fontWeight: '600',
  },
  temperature: {
    fontSize: 17,
    fontWeight: '600',
  },
  empty: {
    alignItems: 'center',
    gap: 10,
  },
  message: {
    fontSize: 14,
    textAlign: 'center',
    paddingHorizontal: 16,
  },
  action: {
    fontSize: 14,
    fontWeight: '600',
    textDecorationLine: 'underline',
  },
});
