import { readdirSync, readFileSync } from 'fs';
import { join } from 'path';

/**
 * The App Group id and the two keys in its suite are string literals in Swift
 * files that cannot import one another's constants (the widget extension, the
 * app target's Foundation-only `QuoteCatalog`, and the Expo module pod), plus
 * two entitlements plists. No compiler sees more than one copy.
 *
 * A Swift copy that drifts still builds and still signs. That process just
 * opens a suite or a key nobody else writes, and the widget renders
 * `BundledDefaults`, or the phrase counters stay at zero, while the app looks
 * fine.
 *
 * Every Swift file is scanned rather than a fixed list, and the copies are
 * COUNTED: a new literal fails the count until it is added here on purpose, and
 * a drifted one stops matching and fails it too.
 */
const GROUP = 'group.com.guilherme44.simple-phone-rn';

const root = join(__dirname, '..', '..', '..');
const source = (path: string): string => readFileSync(join(root, path), 'utf8');

const swiftFiles = ['ios/SimplePhone', 'ios/SimplePhoneWidget', 'modules']
  .flatMap((dir) =>
    readdirSync(join(root, dir), { recursive: true, encoding: 'utf8' }).map((file) => join(dir, file))
  )
  .filter((path) => path.endsWith('.swift') && !path.includes('node_modules'));

const literalsIn = (pattern: RegExp): string[] =>
  swiftFiles.flatMap((path) => Array.from(source(path).matchAll(pattern), (match) => match[1] ?? ''));

/** Only the strings under the application-groups key, not any <string> in the plist. */
const signedGroups = (plist: string): string[] => {
  const block = /<key>com\.apple\.security\.application-groups<\/key>\s*<array>([\s\S]*?)<\/array>/.exec(plist);
  return Array.from((block?.[1] ?? '').matchAll(/<string>([^<]*)<\/string>/g), (match) => match[1] ?? '');
};

const appEntitlements = source('ios/SimplePhone/SimplePhone.entitlements');
const widgetEntitlements = source('ios/SimplePhoneWidget/SimplePhoneWidget.entitlements');

describe('App Group id', () => {
  it('is byte-identical in both entitlements', () => {
    expect(widgetEntitlements).toBe(appEntitlements);
  });

  /**
   * Pinned, not just compared. The old free-team group is unreachable from the
   * Unio team, so putting every copy back on it consistently must fail too.
   */
  it('is the Unio group, and the only one both targets are signed with', () => {
    expect(signedGroups(appEntitlements)).toEqual([GROUP]);
  });

  it('is the group every Swift literal opens, in exactly three files', () => {
    expect(literalsIn(/"(group\.[^"]*)"/g)).toEqual([GROUP, GROUP, GROUP]);
  });

  it('is what the native mock in jest.setup.ts reports', () => {
    expect(source('jest.setup.ts')).toContain(`appGroupId: '${GROUP}'`);
  });
});

describe('suite keys', () => {
  it('names launcher_config the same in the widget, the app and the module', () => {
    expect(literalsIn(/"(launcher_config)"/g)).toHaveLength(3);
  });

  it('names quote_stats the same in its writer and its reader', () => {
    expect(literalsIn(/"(quote_stats)"/g)).toHaveLength(2);
  });
});
