import { readFileSync } from 'fs';
import { join } from 'path';

/**
 * The App Group id is written out five times and no compiler sees more than one
 * of them: two entitlements plists, and a Swift literal in each of three
 * binaries that cannot import one another's constant (the widget extension,
 * the app target's Foundation-only `QuoteCatalog`, and the Expo module pod).
 *
 * A Swift copy that drifts from the entitlements still builds and still signs.
 * That process just opens a suite it does not share, and the widget renders
 * `BundledDefaults` while the app looks fine. Nothing else compares them.
 */
const root = join(__dirname, '..', '..', '..');
const source = (path: string): string => readFileSync(join(root, path), 'utf8');

const appEntitlements = source('ios/SimplePhone/SimplePhone.entitlements');
const widgetEntitlements = source('ios/SimplePhoneWidget/SimplePhoneWidget.entitlements');

const SWIFT_COPIES = [
  'ios/SimplePhoneWidget/ConfigStore.swift',
  'ios/SimplePhone/QuoteCatalog.swift',
  'modules/launcher-native/ios/LauncherNativeModule.swift',
] as const;

const groupsIn = (text: string, pattern: RegExp): string[] =>
  Array.from(text.matchAll(pattern), (match) => match[1] ?? '');

const signed = groupsIn(appEntitlements, /<string>(group\.[^<]*)<\/string>/g);

describe('App Group id', () => {
  it('is byte-identical in both entitlements', () => {
    expect(widgetEntitlements).toBe(appEntitlements);
  });

  it('is the one group both targets are signed with', () => {
    expect(signed).toHaveLength(1);
  });

  it.each(SWIFT_COPIES)('%s opens the signed group', (path) => {
    expect(groupsIn(source(path), /"(group\.[^"]*)"/g)).toEqual(signed);
  });
});
