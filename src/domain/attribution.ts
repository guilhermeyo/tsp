/**
 * The Apple Weather attribution WeatherKit's terms require wherever its data is
 * shown: the mark, and a link to the page that names the other data sources.
 *
 * The native module caches both on disk (`WeatherAttributionStore`), so this
 * only reads its answer. Until the first fetch succeeds there is no image, and
 * the screen draws the text form of the mark instead.
 */

import type { AppLanguage } from './types';

/**
 * The Weather app's name as Apple spells it in each language. Apple's own
 * mark is localized: the image WeatherKit serves a pt-BR phone reads
 * "Tempo" after the logo. TWIN: `attributionName(language:)` in
 * ios/SimplePhoneWidget/WeatherWidgetView.swift, which the widget draws.
 */
export const APPLE_WEATHER_NAMES: Record<AppLanguage, string> = {
  en: 'Weather',
  'pt-BR': 'Tempo',
  es: 'Tiempo',
  ja: '天気',
};

/**
 * The text form of the mark. U+F8FF is the Apple logo in Apple's system
 * fonts, so it renders only on Apple platforms, the only place this runs.
 */
export function appleWeatherText(language: AppLanguage): string {
  return `\uF8FF ${APPLE_WEATHER_NAMES[language]}`;
}

/**
 * Apple's own page of WeatherKit's data sources, the link its get-started guide
 * gives. The Swift side falls back to the same address; this copy covers an
 * answer that never arrives.
 */
export const FALLBACK_LEGAL_PAGE = 'https://developer.apple.com/weatherkit/data-source-attribution/';

export interface Attribution {
  legalPageURL: string;
  /** A `file://` image for light and dark backgrounds, or null for the text form. */
  mark: { light: string; dark: string; aspectRatio: number } | null;
}

export const FALLBACK_ATTRIBUTION: Attribution = { legalPageURL: FALLBACK_LEGAL_PAGE, mark: null };

/**
 * Never throws, and never returns less than a complete attribution: a missing
 * link becomes the fallback page, and a mark with either image or its shape
 * missing becomes the text form. Only an https link is ever opened.
 */
export function parseAttribution(json: string): Attribution {
  let payload: unknown;
  try {
    payload = JSON.parse(json);
  } catch {
    return FALLBACK_ATTRIBUTION;
  }
  if (typeof payload !== 'object' || payload === null) return FALLBACK_ATTRIBUTION;
  const { legalPageURL, markLight, markDark, markAspectRatio } = payload as Record<string, unknown>;

  const link =
    typeof legalPageURL === 'string' && legalPageURL.startsWith('https://')
      ? legalPageURL
      : FALLBACK_LEGAL_PAGE;

  const mark =
    typeof markLight === 'string' &&
    markLight.startsWith('file://') &&
    typeof markDark === 'string' &&
    markDark.startsWith('file://') &&
    typeof markAspectRatio === 'number' &&
    Number.isFinite(markAspectRatio) &&
    markAspectRatio > 0
      ? { light: markLight, dark: markDark, aspectRatio: markAspectRatio }
      : null;

  return { legalPageURL: link, mark };
}
