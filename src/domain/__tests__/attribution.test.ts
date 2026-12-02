import { readFileSync } from 'fs';
import { join } from 'path';

import { APPLE_WEATHER_TEXT, FALLBACK_ATTRIBUTION, FALLBACK_LEGAL_PAGE, parseAttribution } from '../attribution';

/**
 * WeatherKit's terms require the Apple Weather mark and a link to its data
 * sources wherever its data is shown. A parse that returned half of that would
 * be a screen out of compliance with nothing visibly wrong, so every case here
 * ends in a COMPLETE attribution, whether from the module or the fallback.
 */
const root = join(__dirname, '..', '..', '..');
const source = (path: string): string => readFileSync(join(root, path), 'utf8');

const full = {
  legalPageURL: 'https://weatherkit.apple.com/legal-attribution.html',
  markLight: 'file:///var/mobile/x/combined-mark-light.png',
  markDark: 'file:///var/mobile/x/combined-mark-dark.png',
  markAspectRatio: 4.25,
};

describe('parseAttribution', () => {
  it('reads the cached mark and link', () => {
    expect(parseAttribution(JSON.stringify(full))).toEqual({
      legalPageURL: full.legalPageURL,
      mark: { light: full.markLight, dark: full.markDark, aspectRatio: 4.25 },
    });
  });

  it.each([
    ['only one of the two images', { ...full, markDark: null }],
    ['no shape to size it by', { ...full, markAspectRatio: null }],
    ['a shape of zero', { ...full, markAspectRatio: 0 }],
    ['an image from the web', { ...full, markLight: 'https://example.com/mark.png' }],
  ])('draws the text form for %s', (_case, payload) => {
    const attribution = parseAttribution(JSON.stringify(payload));
    expect(attribution.mark).toBeNull();
    expect(attribution.legalPageURL).toBe(full.legalPageURL);
  });

  it.each([
    ['an empty body', ''],
    ['not JSON', 'nope'],
    ['an empty object', '{}'],
    ['a link that is not https', JSON.stringify({ ...full, legalPageURL: 'javascript:alert(1)' })],
  ])('falls back to Apple data-source page for %s', (_case, json) => {
    expect(parseAttribution(json).legalPageURL).toBe(FALLBACK_LEGAL_PAGE);
  });

  it('is complete before anything was ever fetched', () => {
    expect(parseAttribution('{}')).toEqual(FALLBACK_ATTRIBUTION);
  });
});

describe('the Swift twins', () => {
  it('falls back to the same page in the module as here', () => {
    const swift = /fallbackLegalPage = "([^"]+)"/.exec(source('modules/launcher-native/ios/WeatherForecast.swift'));
    expect(swift?.[1]).toBe(FALLBACK_LEGAL_PAGE);
  });

  /** The widget draws the text form; the screen falls back to it. One mark. */
  it('writes the text mark the way the widget does', () => {
    const swift = /Text\(verbatim: "\\u\{F8FF\} Weather"\)/.test(
      source('ios/SimplePhoneWidget/WeatherWidgetView.swift')
    );
    expect(swift).toBe(true);
    expect(APPLE_WEATHER_TEXT).toBe('\uF8FF Weather');
  });
});
