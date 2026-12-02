import { Stack, useTheme as useNavigationTheme } from 'expo-router';
import { SymbolView } from 'expo-symbols';
import { Fragment, useEffect, useRef, useState } from 'react';
import {
  ActivityIndicator,
  Image,
  Keyboard,
  Linking,
  Pressable,
  ScrollView,
  StyleSheet,
  Switch,
  Text,
  TextInput,
  View,
} from 'react-native';

import { SegmentedControl } from '@/components/SegmentedControl';
import { WeatherPreviewCard } from '@/components/WeatherPreviewCard';
import { APPLE_WEATHER_NAMES, appleWeatherText, parseAttribution, type Attribution } from '@/domain/attribution';
import { resolvePlace, searchPlaces, type PlaceCandidate } from '@/domain/geocoding';
import { TEMPERATURE_UNITS, type TemperatureUnit } from '@/domain/types';
import { useStrings } from '@/i18n/useStrings';
import { useLauncherStore } from '@/store/LauncherStore';

import { LauncherNative } from '../../modules/launcher-native';

const SECTION_INSET = 20;
const ROW_PADDING = 16;

/** The Apple Weather mark's height, the footnote line it sits on. */
const MARK_HEIGHT = 13;

/**
 * Long enough that typing "Sao Paulo" is one request rather than nine, short
 * enough that the list appears while the finger is still on the keyboard.
 */
const DEBOUNCE_MS = 350;

/**
 * Two decimals is about a kilometre: finer than any forecast needs, and coarse
 * enough that what is stored, and what WeatherKit is asked about, is a city
 * rather than an address. The widget's cache compares at this precision too.
 */
function roundCoordinate(value: number): number {
  return Math.round(value * 100) / 100;
}

/**
 * `failed` is a separate state from an empty `places` on purpose. "No city
 * matched" and "the search never answered" look identical if you only count
 * rows, and telling a user their city does not exist because their Wi-Fi is
 * down is the kind of quiet lie this app has already cost hours to.
 */
type SearchState =
  | { status: 'idle' }
  | { status: 'searching' }
  | { status: 'done'; places: PlaceCandidate[] }
  | { status: 'failed' };

/**
 * Where the weather widget gets its city and its unit. Its weekday names follow
 * the language, which is set on the hub and no longer has a row here.
 *
 * Also the destination of the widget's own tap: `simplephonern://weather` is a
 * new HOST on the existing scheme, so `RelayRoute` in the app target
 * declines it and Expo Router routes it here.
 */
export default function WeatherScreen() {
  const store = useLauncherStore();
  const { theme, weather, language } = store.config;
  const s = useStrings();
  const { colors } = useNavigationTheme();

  const secondaryLabel = theme.isDark ? 'rgba(235, 235, 245, 0.6)' : 'rgba(60, 60, 67, 0.6)';
  const tertiaryLabel = theme.isDark ? 'rgba(235, 235, 245, 0.3)' : 'rgba(60, 60, 67, 0.3)';

  const [query, setQuery] = useState('');
  /**
   * Every way into choosing a city lands here: the city row, and the action
   * under an empty or failed preview. Focusing the field raises the keyboard
   * and the scroll view brings the field above it.
   */
  const searchField = useRef<TextInput>(null);
  const focusSearch = (): void => searchField.current?.focus();

  /**
   * The row being turned into coordinates, or the one that could not be. A
   * search lists names only; the tap is what asks Apple Maps where the place
   * is. See `CitySearch.swift`.
   */
  const [pick, setPick] = useState<{ id: string; status: 'resolving' | 'failed' } | null>(null);
  /** The latest tap, so an answer for an earlier one is dropped. */
  const latestPick = useRef<string | null>(null);

  /**
   * The Apple Weather mark and its link, which WeatherKit's terms require
   * wherever its data is shown. Null only for the moment the module takes to
   * read its cache, so the text form never flashes before the image.
   */
  const [attribution, setAttribution] = useState<Attribution | null>(null);

  /**
   * The last answer the city search gave, and which query it answered. What is
   * on screen is DERIVED from it: an empty field is idle, and a query whose
   * answer has not arrived yet is searching. A response is stored only while
   * its effect is still current, so a slow answer for "Sa" landing after a fast
   * one for "Sao Paulo" is dropped by the cleanup rather than replacing it.
   */
  const trimmed = query.trim();
  const [answer, setAnswer] = useState<{ key: string; search: SearchState } | null>(null);

  useEffect(() => {
    if (trimmed === '') return;
    let cancelled = false;
    const timer = setTimeout(() => {
      void searchPlaces(trimmed).then((outcome) => {
        if (cancelled) return;
        setAnswer({
          key: trimmed,
          search:
            outcome.status === 'failed'
              ? { status: 'failed' }
              : { status: 'done', places: outcome.places },
        });
      });
    }, DEBOUNCE_MS);

    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [trimmed]);

  const search: SearchState =
    trimmed === ''
      ? { status: 'idle' }
      : answer?.key === trimmed
        ? answer.search
        : { status: 'searching' };

  // Only with weather on and a city set: otherwise no Apple data is on
  // screen, and nothing but the search text should leave the phone.
  const hasCity = weather.enabled && weather.latitude !== null;
  useEffect(() => {
    if (!hasCity) return;
    let cancelled = false;
    void LauncherNative.weatherAttributionJSON()
      .then((json) => {
        if (!cancelled) setAttribution(parseAttribution(json));
      })
      .catch(() => {
        if (!cancelled) setAttribution(parseAttribution(''));
      });
    return () => {
      cancelled = true;
    };
  }, [hasCity]);

  /**
   * No city is ever chosen for the user. With none set, the preview says so
   * and the search field below it is the whole of the first-run flow: no
   * guess from the network, no location prompt.
   */
  async function choose(candidate: PlaceCandidate): Promise<void> {
    latestPick.current = candidate.id;
    setPick({ id: candidate.id, status: 'resolving' });
    const outcome = await resolvePlace(candidate.id);
    if (latestPick.current !== candidate.id) return;

    if (outcome.status === 'failed') {
      setPick({ id: candidate.id, status: 'failed' });
      return;
    }
    latestPick.current = null;
    setPick(null);
    store.setWeatherPlace({
      latitude: roundCoordinate(outcome.place.latitude),
      longitude: roundCoordinate(outcome.place.longitude),
      placeName: outcome.place.name,
    });
    // Emptying the field clears the result list, and the effect's cleanup
    // drops any answer still in flight.
    setQuery('');
    Keyboard.dismiss();
  }

  function edit(text: string): void {
    // A new query is a new list, and a failure about a row of the old one
    // would point at nothing.
    latestPick.current = null;
    setPick(null);
    // The answer is keyed by its text, so typing back to a query that failed
    // would show that failure again at once, with no spinner, while the retry
    // is still running. Any change of query forgets the last answer.
    if (text.trim() !== trimmed) setAnswer(null);
    setQuery(text);
  }

  function selectUnit(unit: TemperatureUnit): void {
    store.setTemperatureUnit(unit);
  }

  return (
    <>
      <Stack.Screen options={{ title: s.sectionWeather }} />
      <ScrollView
        contentInsetAdjustmentBehavior="automatic"
        style={{ backgroundColor: colors.background }}
        contentContainerStyle={styles.content}
        keyboardShouldPersistTaps="handled"
        automaticallyAdjustKeyboardInsets
      >
        {/*
          The preview sits ABOVE the controls, so choosing a city or flipping
          the unit shows its result in place instead of sending the user to the
          home screen to find out.
        */}
        <View style={styles.previewRow}>
          <WeatherPreviewCard
            weather={weather}
            theme={theme}
            language={language}
            onChooseCity={focusSearch}
          />

          {/*
            Under the card, because the card is where WeatherKit's data is
            shown, and only once there is a city: with none, nothing from
            Apple is on screen yet. The widget carries the mark too; the link
            can only live here, since a widget cannot open a web page.
          */}
          {hasCity && (
            <View style={styles.attribution}>
              {attribution === null ? null : (
                <>
                  {attribution.mark === null ? (
                    <Text
                      style={[styles.attributionText, { color: secondaryLabel }]}
                      accessibilityLabel={`Apple ${APPLE_WEATHER_NAMES[language]}`}
                    >
                      {appleWeatherText(language)}
                    </Text>
                  ) : (
                    <Image
                      source={{ uri: theme.isDark ? attribution.mark.dark : attribution.mark.light }}
                      style={{ height: MARK_HEIGHT, width: MARK_HEIGHT * attribution.mark.aspectRatio }}
                      resizeMode="contain"
                      accessibilityLabel={`Apple ${APPLE_WEATHER_NAMES[language]}`}
                    />
                  )}
                  <Pressable
                    accessibilityRole="link"
                    hitSlop={8}
                    onPress={() => void Linking.openURL(attribution.legalPageURL)}
                  >
                    <Text style={[styles.attributionText, { color: colors.primary }]}>
                      {s.weatherOtherSources}
                    </Text>
                  </Pressable>
                </>
              )}
            </View>
          )}
        </View>

        <View style={[styles.card, { backgroundColor: colors.card }]}>
          <View style={styles.row}>
            <Text style={[styles.rowLabel, { color: colors.text }]}>{s.weatherEnable}</Text>
            <Switch
              value={weather.enabled}
              onValueChange={(enabled) => store.setWeatherEnabled(enabled)}
            />
          </View>
        </View>

        <Text style={[styles.sectionHeader, { color: secondaryLabel }]}>{s.weatherSectionCity}</Text>

        {/*
          A row that looks like it does something, because it does: the city is
          chosen by searching, and this is the first place anyone taps to change
          it. The hint names the action for VoiceOver.
        */}
        <View style={[styles.card, { backgroundColor: colors.card }]}>
          <Pressable
            accessibilityRole="button"
            accessibilityHint={weather.placeName === '' ? s.weatherChooseCity : s.weatherChangeCity}
            style={styles.row}
            onPress={focusSearch}
          >
            <Text style={[styles.rowLabel, { color: colors.text }]}>{s.weatherForecastFor}</Text>
            <View style={styles.cityValue}>
              <Text
                style={[
                  styles.value,
                  { color: weather.placeName === '' ? tertiaryLabel : secondaryLabel },
                ]}
                numberOfLines={1}
              >
                {weather.placeName === '' ? s.weatherNoCityYet : weather.placeName}
              </Text>
              <SymbolView
                name="magnifyingglass"
                size={15}
                weight="semibold"
                tintColor={tertiaryLabel}
                style={styles.searchGlyph}
              />
            </View>
          </Pressable>
        </View>

        <Text style={[styles.sectionHeader, { color: secondaryLabel }]}>
          {s.weatherSectionSearch}
        </Text>

        <View style={[styles.card, { backgroundColor: colors.card }]}>
          <View style={styles.row}>
            <TextInput
              ref={searchField}
              value={query}
              onChangeText={edit}
              placeholder={s.weatherSearchHint}
              placeholderTextColor={secondaryLabel}
              style={[styles.input, { color: colors.text }]}
              keyboardAppearance={theme.isDark ? 'dark' : 'light'}
              autoCorrect={false}
              autoCapitalize="words"
              returnKeyType="search"
              clearButtonMode="while-editing"
            />
            {search.status === 'searching' && <ActivityIndicator color={secondaryLabel} />}
          </View>

          {search.status === 'done' &&
            search.places.map((place) => (
              <Fragment key={place.id}>
                <View style={[styles.separator, { backgroundColor: colors.border }]} />
                <Pressable
                  accessibilityRole="button"
                  style={styles.row}
                  disabled={pick?.status === 'resolving'}
                  onPress={() => void choose(place)}
                >
                  <View style={styles.result}>
                    <Text style={[styles.rowLabel, { color: colors.text }]} numberOfLines={1}>
                      {place.title}
                    </Text>
                    {place.subtitle !== '' && (
                      <Text style={[styles.subtitle, { color: secondaryLabel }]} numberOfLines={1}>
                        {place.subtitle}
                      </Text>
                    )}
                  </View>
                  {pick?.id === place.id && pick.status === 'resolving' ? (
                    <ActivityIndicator color={secondaryLabel} />
                  ) : (
                    <SymbolView
                      name="chevron.right"
                      size={14}
                      weight="semibold"
                      tintColor={tertiaryLabel}
                      style={styles.chevron}
                    />
                  )}
                </Pressable>
              </Fragment>
            ))}

          {search.status === 'done' && pick?.status === 'failed' && (
            <>
              <View style={[styles.separator, { backgroundColor: colors.border }]} />
              <View style={styles.row}>
                <Text style={[styles.message, { color: colors.notification }]}>
                  {s.weatherPickFailed}
                </Text>
              </View>
            </>
          )}

          {/*
            Both of these are said out loud rather than left as an empty list.
            An empty list means "your city does not exist", which is a lie when
            the request never left the phone.
          */}
          {search.status === 'done' && search.places.length === 0 && (
            <>
              <View style={[styles.separator, { backgroundColor: colors.border }]} />
              <View style={styles.row}>
                <Text style={[styles.message, { color: secondaryLabel }]}>
                  {s.weatherSearchNoMatch(query.trim())}
                </Text>
              </View>
            </>
          )}

          {search.status === 'failed' && (
            <>
              <View style={[styles.separator, { backgroundColor: colors.border }]} />
              <View style={styles.row}>
                <Text style={[styles.message, { color: colors.notification }]}>
                  {s.weatherSearchFailed}
                </Text>
              </View>
            </>
          )}
        </View>

        <Text style={[styles.footer, { color: secondaryLabel }]}>{s.weatherFooterPrivacy}</Text>

        <Text style={[styles.sectionHeader, { color: secondaryLabel }]}>
          {s.weatherSectionUnits}
        </Text>

        <View style={[styles.card, { backgroundColor: colors.card }]}>
          {/*
            Same shape as the Alignment row on Appearance: the control alone,
            full width, with the label kept for VoiceOver only.
          */}
          <View style={styles.segmentRow}>
            <SegmentedControl
              accessibilityLabel={s.a11yTemperatureUnit}
              options={TEMPERATURE_UNITS}
              labels={s.temperatureUnitLabels}
              value={weather.unit}
              onChange={selectUnit}
              isDark={theme.isDark}
            />
          </View>
        </View>

        {/*
          This screen used to end with a Language section pointing at
          /language, plus a footer promising the widget's weekday names follow
          "this setting, not the phone's language". Both are gone: the setting
          now drives the entire interface, so it lives once, on the hub, and the
          footer's distinction stopped being interesting the moment the phone's
          language became the first-run default.
        */}
        <Text style={[styles.footer, { color: secondaryLabel }]}>{s.weatherFooterUnits}</Text>
      </ScrollView>
    </>
  );
}

const styles = StyleSheet.create({
  previewRow: {
    paddingHorizontal: SECTION_INSET + 12,
    paddingVertical: 12,
  },
  attribution: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'center',
    gap: 12,
    minHeight: 20,
    paddingTop: 10,
  },
  attributionText: {
    fontSize: 13,
  },
  content: {
    paddingTop: 24,
    paddingBottom: 48,
  },
  sectionHeader: {
    fontSize: 13,
    // Rendered as written, like SwiftUI's Form. Do not uppercase.
    paddingHorizontal: SECTION_INSET + ROW_PADDING,
    paddingTop: 24,
    paddingBottom: 8,
  },
  footer: {
    fontSize: 13,
    paddingHorizontal: SECTION_INSET + ROW_PADDING,
    paddingTop: 8,
  },
  card: {
    marginHorizontal: SECTION_INSET,
    borderRadius: 10,
    overflow: 'hidden',
  },
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    minHeight: 44,
    paddingHorizontal: ROW_PADDING,
    paddingVertical: 8,
    gap: 12,
  },
  rowLabel: {
    fontSize: 17,
  },
  segmentRow: {
    justifyContent: 'center',
    minHeight: 44,
    paddingHorizontal: ROW_PADDING,
    paddingVertical: 8,
  },
  result: {
    flexShrink: 1,
    gap: 2,
  },
  subtitle: {
    fontSize: 13,
  },
  message: {
    fontSize: 15,
    flexShrink: 1,
  },
  value: {
    fontSize: 17,
    flexShrink: 1,
  },
  input: {
    flex: 1,
    fontSize: 17,
  },
  chevron: {
    width: 10,
    height: 16,
  },
  cityValue: {
    flexDirection: 'row',
    alignItems: 'center',
    flexShrink: 1,
    gap: 8,
  },
  searchGlyph: {
    width: 16,
    height: 16,
  },
  separator: {
    height: StyleSheet.hairlineWidth,
    marginLeft: ROW_PADDING,
  },
});
