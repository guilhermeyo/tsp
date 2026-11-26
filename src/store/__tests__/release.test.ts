import { readFileSync } from 'fs';
import { join } from 'path';

/**
 * What the App Store build is, pinned against the files that decide it.
 *
 * None of this fails a build when it drifts. A widget whose version differs
 * from its app is rejected at upload; a bundle id typed differently in one
 * configuration signs a different app; a Release config without dSYMs ships
 * crash reports nobody can read; a usage description for an API the app does
 * not call is a question from App Review. Each of those is found weeks later,
 * by someone else, so they are checked here instead.
 *
 * Plists are read with patterns rather than a parser, like `appGroup.test.ts`,
 * so the suite needs nothing but Node.
 */
const root = join(__dirname, '..', '..', '..');
const source = (path: string): string => readFileSync(join(root, path), 'utf8');

const APP_ID = 'com.guilherme44.tsp';
const WIDGET_ID = 'com.guilherme44.tsp.widget';
const TEAM = 'QLS3CMFZ92';

const pbxproj = source('ios/SimplePhone.xcodeproj/project.pbxproj');
const appPlist = source('ios/SimplePhone/Info.plist');
const appJson = JSON.parse(source('app.json')) as {
  expo: { version: string; ios: { bundleIdentifier: string } };
};

/** Every value a build setting takes, across every configuration that sets it. */
const settings = (name: string): string[] =>
  Array.from(
    pbxproj.matchAll(new RegExp(`^\\s*${name} = ("?)([^";]*)\\1;`, 'gm')),
    (match) => match[2] ?? ''
  );

/** The build settings of every configuration of one target, by name. */
const configurationsOf = (target: string): string[] => {
  const list = new RegExp(
    `Build configuration list for PBXNativeTarget "${target}" \\*/ = \\{[\\s\\S]*?buildConfigurations = \\(([\\s\\S]*?)\\);`
  ).exec(pbxproj)?.[1];
  const ids = Array.from((list ?? '').matchAll(/([0-9A-Z]{24}) \/\*/g), (match) => match[1]);
  return ids.map(
    (id) => new RegExp(`${id} /\\* \\w+ \\*/ = \\{[\\s\\S]*?buildSettings = \\{([\\s\\S]*?)\\n\\t\\t\\t\\};`).exec(pbxproj)?.[1] ?? ''
  );
};

const plistString = (plist: string, key: string): string | undefined =>
  new RegExp(`<key>${key}</key>\\s*<string>([^<]*)</string>`).exec(plist)?.[1];

const plistBool = (plist: string, key: string): boolean | undefined => {
  const match = new RegExp(`<key>${key}</key>\\s*<(true|false)/>`).exec(plist);
  return match === null ? undefined : match[1] === 'true';
};

const plistArray = (plist: string, key: string): string[] => {
  const block = new RegExp(`<key>${key}</key>\\s*<array>([\\s\\S]*?)</array>`).exec(plist)?.[1];
  return Array.from((block ?? '').matchAll(/<string>([^<]*)<\/string>/g), (match) => match[1] ?? '');
};

describe('bundle ids', () => {
  it('names the app the same in both configurations and in app.json', () => {
    const app = configurationsOf('SimplePhone').map((c) => /PRODUCT_BUNDLE_IDENTIFIER = ([^;]*);/.exec(c)?.[1]);
    expect(app).toEqual([APP_ID, APP_ID]);
    expect(appJson.expo.ios.bundleIdentifier).toBe(APP_ID);
  });

  /** An extension's id must sit under its app's, or the upload is refused. */
  it('puts the widget under the app', () => {
    const widget = configurationsOf('SimplePhoneWidget').map(
      (c) => /PRODUCT_BUNDLE_IDENTIFIER = ([^;]*);/.exec(c)?.[1]
    );
    expect(widget).toEqual([WIDGET_ID, WIDGET_ID]);
    expect(WIDGET_ID.startsWith(`${APP_ID}.`)).toBe(true);
  });

  it('has no other bundle id anywhere in the project', () => {
    expect(new Set(settings('PRODUCT_BUNDLE_IDENTIFIER'))).toEqual(new Set([APP_ID, WIDGET_ID]));
  });
});

describe('version', () => {
  /** App Store Connect rejects a build whose extension reports another version. */
  it('is one marketing version, the one app.json carries', () => {
    const versions = settings('MARKETING_VERSION');
    expect(versions).toHaveLength(4);
    expect(new Set(versions)).toEqual(new Set([appJson.expo.version]));
  });

  it('is one build number', () => {
    const builds = settings('CURRENT_PROJECT_VERSION');
    expect(builds).toHaveLength(4);
    expect(new Set(builds).size).toBe(1);
  });

  it('reaches the app through the build settings, not a literal', () => {
    expect(plistString(appPlist, 'CFBundleShortVersionString')).toBe('$(MARKETING_VERSION)');
    expect(plistString(appPlist, 'CFBundleVersion')).toBe('$(CURRENT_PROJECT_VERSION)');
  });
});

describe('signing and devices', () => {
  it('signs both targets automatically under the Unio team, in every configuration', () => {
    for (const target of ['SimplePhone', 'SimplePhoneWidget']) {
      for (const config of configurationsOf(target)) {
        expect(config).toContain(`DEVELOPMENT_TEAM = ${TEAM};`);
        expect(config).toContain('CODE_SIGN_STYLE = Automatic;');
      }
    }
  });

  it('builds for iPhone only, app and widget alike', () => {
    expect(new Set(settings('TARGETED_DEVICE_FAMILY'))).toEqual(new Set(['1']));
  });

  /**
   * The widget's containerBackground and contentMarginsDisabled are iOS 17
   * APIs; see docs/app-store.md. Every copy of the number agrees.
   */
  it('targets iOS 17.0 everywhere the number is written', () => {
    expect(new Set(settings('IPHONEOS_DEPLOYMENT_TARGET'))).toEqual(new Set(['17.0']));
    expect(JSON.parse(source('ios/Podfile.properties.json'))['ios.deploymentTarget']).toBe('17.0');
    expect(source('modules/launcher-native/ios/LauncherNative.podspec')).toContain(":ios => '17.0'");
  });

  /** Without them a crash report from the store is a column of addresses. */
  it('writes dSYMs for every Release build', () => {
    const releases = Array.from(
      pbxproj.matchAll(/\/\* Release \*\/ = \{[\s\S]*?buildSettings = \{([\s\S]*?)\n\t\t\t\};/g),
      (match) => match[1] ?? ''
    );
    expect(releases).toHaveLength(3);
    for (const release of releases) {
      const format = /DEBUG_INFORMATION_FORMAT = "?([^";]*)"?;/.exec(release)?.[1];
      expect(format).toBe('dwarf-with-dsym');
    }
  });
});

describe('the app Info.plist', () => {
  it('is named TSP under the icon', () => {
    expect(plistString(appPlist, 'CFBundleDisplayName')).toBe('TSP');
  });

  it('declares no non-exempt encryption, so the upload asks nothing', () => {
    expect(plistBool(appPlist, 'ITSAppUsesNonExemptEncryption')).toBe(false);
  });

  it('allows no arbitrary loads', () => {
    expect(plistBool(appPlist, 'NSAllowsArbitraryLoads')).not.toBe(true);
  });

  /** The one scheme, and the one the widget links. See AGENTS.md. */
  it('registers exactly the relay scheme', () => {
    expect(plistArray(appPlist, 'CFBundleURLSchemes')).toEqual(['simplephonern']);
  });

  it('is portrait only', () => {
    expect(plistArray(appPlist, 'UISupportedInterfaceOrientations')).toEqual([
      'UIInterfaceOrientationPortrait',
    ]);
  });

  it('declares the four languages the app speaks', () => {
    expect(plistArray(appPlist, 'CFBundleLocalizations')).toEqual(['en', 'pt-BR', 'es', 'ja']);
  });

  /**
   * Nothing here asks for a permission: no location, camera, contacts or
   * tracking. A purpose string for an API the app does not call is a question
   * from App Review, and one that is missing for an API it does call is a crash.
   * Adding one means adding the API, and updating docs/app-store.md with it.
   */
  it('carries no usage description', () => {
    expect(appPlist).not.toMatch(/<key>NS\w+UsageDescription<\/key>/);
  });
});

describe('the relay scheme', () => {
  /**
   * The native suite checks that the widget and the app's parser agree, and
   * this file pins Info.plist. Renaming both Swift constants together would
   * pass both and send every widget tap to a scheme nothing registers, so the
   * four copies are compared here, against the one iOS reads.
   */
  it('is the same in the widget, the parser, app.json and Info.plist', () => {
    const swiftScheme = (path: string): string | undefined =>
      /static let scheme = "([^"]*)"/.exec(source(path))?.[1];
    const registered = plistArray(appPlist, 'CFBundleURLSchemes');
    expect(registered).toHaveLength(1);
    expect(swiftScheme('ios/SimplePhone/RelayRoute.swift')).toBe(registered[0]);
    expect(swiftScheme('ios/SimplePhoneWidget/DeepLink.swift')).toBe(registered[0]);
    expect((JSON.parse(source('app.json')) as { expo: { scheme: string } }).expo.scheme).toBe(registered[0]);
  });
});

describe('widget identity', () => {
  /**
   * WidgetKit stores the kind for every widget already placed. Renaming one
   * blanks them all, on every device, with no migration. See AGENTS.md.
   */
  it('keeps both kinds exactly as placed widgets know them', () => {
    expect(source('ios/SimplePhoneWidget/LauncherWidget.swift')).toContain('kind: "SimplePhoneLauncher"');
    expect(source('ios/SimplePhoneWidget/WeatherWidget.swift')).toContain('kind: "SimplePhoneWeather"');
  });

  /** The app nudges the weather widget by kind on every relay. */
  it('reloads the weather widget by its real kind', () => {
    expect(source('ios/SimplePhone/AppDelegate.swift')).toContain('reloadTimelines(ofKind: "SimplePhoneWeather")');
  });
});

describe('privacy manifests', () => {
  const app = source('ios/SimplePhone/PrivacyInfo.xcprivacy');
  const widget = source('ios/SimplePhoneWidget/PrivacyInfo.xcprivacy');

  /** The reasons listed for one API category. Plist keys are sorted, so the reasons follow the type. */
  const reasons = (manifest: string, category: string): string[] => {
    const block = new RegExp(
      `<string>NSPrivacyAccessedAPICategory${category}</string>\\s*<key>NSPrivacyAccessedAPITypeReasons</key>\\s*<array>([\\s\\S]*?)</array>`
    ).exec(manifest)?.[1];
    return Array.from((block ?? '').matchAll(/<string>([^<]*)<\/string>/g), (match) => match[1] ?? '');
  };

  it.each([
    ['app', app],
    ['widget', widget],
  ])('the %s tracks nothing and contacts no tracking domain', (_name, manifest) => {
    expect(plistBool(manifest, 'NSPrivacyTracking')).toBe(false);
    expect(plistArray(manifest, 'NSPrivacyTrackingDomains')).toEqual([]);
  });

  /**
   * City-level location reaches Open-Meteo and an IP lookup, both of which
   * can log it. docs/app-store.md derives the nutrition label from this.
   */
  it.each([
    ['app', app],
    ['widget', widget],
  ])('the %s declares coarse location, for the app, unlinked, and nothing else', (_name, manifest) => {
    expect(Array.from(manifest.matchAll(/<string>(NSPrivacyCollectedDataType\w+)<\/string>/g), (m) => m[1])).toEqual([
      'NSPrivacyCollectedDataTypeCoarseLocation',
      'NSPrivacyCollectedDataTypePurposeAppFunctionality',
    ]);
    expect(plistBool(manifest, 'NSPrivacyCollectedDataTypeLinked')).toBe(false);
    expect(plistBool(manifest, 'NSPrivacyCollectedDataTypeTracking')).toBe(false);
  });

  /** Both processes open the App Group suite, and fall back to their own. */
  it.each([
    ['app', app],
    ['widget', widget],
  ])('the %s gives reasons for its own defaults and the App Group', (_name, manifest) => {
    expect(reasons(manifest, 'UserDefaults').sort()).toEqual(['1C8F.1', 'CA92.1']);
  });

  it('gives the app the reasons its pods need', () => {
    expect(reasons(app, 'FileTimestamp')).toContain('C617.1');
    expect(reasons(app, 'SystemBootTime')).toContain('35F9.1');
    expect(reasons(app, 'DiskSpace')).toContain('E174.1');
  });

  it('copies the app manifest into the app', () => {
    expect(pbxproj).toMatch(/PrivacyInfo\.xcprivacy in Resources \*\/,/);
  });

  /**
   * The widget folder is synchronized: a file in it joins the target unless a
   * membership exception keeps it out, which is how Info.plist is excluded.
   */
  it('does not keep the widget manifest out of the widget', () => {
    const exceptions = /membershipExceptions = \(([\s\S]*?)\);/.exec(pbxproj)?.[1] ?? '';
    expect(exceptions).not.toContain('PrivacyInfo.xcprivacy');
  });
});
