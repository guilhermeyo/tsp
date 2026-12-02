# AGENTS.md

Rules for anyone, human or agent, writing code in this repo.

Read `README.md` for what the app is and why it is built this way. Read `docs/native-notes.md`
before touching Swift. This file is the short list of things that will break something if you get
them wrong.

---

## Expo has changed

Do not write Expo code from memory. The API surface has moved substantially and most search results
are stale.

**Read the versioned docs: https://docs.expo.dev/versions/v57.0.0/**

Specifically stale advice to ignore: the old bridge module API with `RCT_EXPORT_METHOD` (replaced by
the Expo Modules API), and anything about `expo eject` (that command no longer exists).

Note that most Expo docs assume CNG, where `ios/` is generated. **This project is bare** — `ios/` is
committed source. See `docs/native-notes.md` part 3 and the README section "This is a bare project".

---

## Repo shape

```
index.js                  the entry point. `main` in package.json points HERE, not at
                          expo-router/entry, so the debug overlay can load first.
app.json                  JS-side config only: scheme, name, build properties.
ios/                      the Xcode project. TWO TARGETS. COMMITTED. SOURCE.
  SimplePhone/            the app target. AppDelegate (the relay, React Native),
                          SceneDelegate (the window, every URL and the two lifecycle
                          moments the cover needs), QuoteScreen (when the cover
                          exists), CoverChrome (what it looks like), QuoteCatalog
                          (phrases and tallies), and RelayGate, RelayReturn and
                          RelayRoute (the pure rules, Foundation only, the only
                          tested Swift here, with the widget's DeepLink).
  SimplePhoneWidget/      Swift for the WidgetKit extension.
modules/launcher-native/  Swift for the local Expo module.          COMMITTED. SOURCE.
src/                      the React Native app. TypeScript, strict.
scripts/                  the two native test runners, and brand asset generation.
docs/                     teaching notes (part 4 is the relay cover), and app-store.md,
                          the release.
```

**`ios/` is source here, not output.** That is the opposite of a default Expo project.

### Never run `expo prebuild`

```bash
npx expo prebuild   # NEVER. Clears and regenerates ios/ by default as of SDK 57.
```

It would delete the committed Xcode project, both targets, and every hand edit, with no prompt. This
project was converted to bare deliberately; prebuild is the one command that undoes it.

`pod install` is fine and expected after any JS dependency change. It rewrites `Pods/` and the
workspace, not `SimplePhone.xcodeproj`.

Changes belong in exactly three places now:

| What you want to change                | Where it goes                        |
| -------------------------------------- | ------------------------------------ |
| Bundle id, entitlements, plist, targets | Xcode, in `ios/`                    |
| Scheme, JS-side Expo config             | `app.json`                          |
| Anything that must run before the app   | `index.js`                          |

`app.json` still lists `ios.bundleIdentifier` and `ios.entitlements`. **Those are inert.** They were
consumed once when the project was generated. Editing them now changes nothing.

### Adding Swift to the widget

`ios/SimplePhoneWidget/` is a `PBXFileSystemSynchronizedRootGroup` (Xcode 16+). Drop a `.swift` file
in and it joins the target automatically, no pbxproj edit required.

### Adding Swift to the APP target is NOT the same

`ios/SimplePhone/` is **not** a synchronized group. A new `.swift` file there is invisible to the
build until it is registered in `project.pbxproj` in four places: `PBXBuildFile`, `PBXFileReference`,
the group's `children`, and the target's `Sources` phase. Mirror an existing entry such as
`RelayGate.swift` and keep the ids unique.

The failure is loud but misleading: `cannot find 'X' in scope` at every call site, as though the type
were never written.

### After renaming the project directory

CocoaPods bakes absolute paths into cached podspecs under `~/Library/Caches/CocoaPods`, and
`pod install` reuses them, so it will happily rewrite the OLD path back into the generated xcconfigs.
Symptoms are unrelated-looking: a missing `React-VFS.yaml`, or `hermesc: No such file or directory`
only in Release, since Debug never bundles. Delete the stale cached specs and reinstall:

```bash
grep -rl "<old-dir-name>" ~/Library/Caches/CocoaPods | xargs rm -f
cd ios && pod install
```

---

## Things that silently destroy user data

Both of these fail with no error, no log, and no crash. They are the reason this file exists.

### 1. Never write config through an object-bridging API

Always `JSON.stringify` a plain object and hand the native side a **string**.

Object bridging coerces the JS boolean `true` to `1`. Swift's
`decodeIfPresent(Bool.self, forKey: .isDark)` then **throws** `typeMismatch` (it returns `nil` only
for absent or null keys). The throw escapes `Theme`'s resilient init, `ConfigStore.load()`'s `try?`
swallows it, and the entire `LauncherConfig` resets to `.default`. Every app the user added is gone.

This is why the local module in `modules/launcher-native/` takes a `String` and never an object, and
why no off-the-shelf key-value bridge is used. Full chain in `README.md`.

### 2. Never rename the widget `kind` string

`"SimplePhoneLauncher"` in `ios/SimplePhoneWidget/LauncherWidget.swift`. WidgetKit persists it for widgets
already placed on home screens. Renaming it blanks every one of them, on every device, permanently.
There is no migration API.

---

## The data contract

Byte-identical, non-negotiable. The JSON is what the old Swift app wrote; the App Group is not, see
below.

```
App Group:        group.br.dev.unio.tsp
UserDefaults key: launcher_config
Signing team:     Unio Innovation Ltda, QLS3CMFZ92
Bundle ids:       br.dev.unio.tsp, and br.dev.unio.tsp.widget for the widget
```

Every id sits under `br.dev.unio`, the publisher's domain (`unio.dev.br`) reversed. The earlier
`com.guilherme44.*` ids were development-only and nothing was published under them. Once a build is
uploaded the bundle ids are permanent; do not change them again. `src/store/__tests__/release.test.ts`
pins them in every build configuration and in `app.json`, and fails if the old prefix appears in
anything that ships.

```json
{"apps":[{"id":"<uuid>","name":"...","urlString":"..."}],
 "theme":{"isDark":true,"font":"monospaced","alignment":"center","size":"large"}}
```

Enum values are the lowercase Swift case names verbatim:

- `font`: `monospaced` | `system` | `rounded` | `serif`
- `alignment`: `leading` | `center` | `trailing`
- `size`: `small` | `medium` | `large` | `extraLarge`

Point sizes are two separate tables. Do not mix them:

- Widget and in-app preview: **20 / 28 / 36 / 44**
- In-app list rows: **17 / 22 / 28 / 34**

The App Group id lives in two entitlements plists that must match byte for byte. Both also carry
`com.apple.developer.weatherkit`, so the two files are identical as a whole, and
`appGroup.test.ts` compares them that way. A stray space fails signing with a message that does not
mention the group:

```bash
plutil -p ios/SimplePhone/SimplePhone.entitlements
plutil -p ios/SimplePhoneWidget/SimplePhoneWidget.entitlements
```

It is also a Swift literal in `ConfigStore.swift`, `QuoteCatalog.swift` and
`LauncherNativeModule.swift`. A drift there does not fail signing: the build runs and the widget
stops seeing the app. `src/store/__tests__/appGroup.test.ts` checks all five copies, and counts the
`launcher_config` and `quote_stats` literals too.

The groups before this one were development-only: `group.com.guilherme44.simple-phone` (the free
personal team and the old Swift app) and `group.com.guilherme44.tsp` (the Unio development builds).
A process opens only the groups it is signed with, and no build here is signed with either, so do not
write code that tries to read them. A phone moves its data into a new group once, by hand, and
uninstalling the last app in a group deletes its container: export the data first. See the README,
"The App Group story".

---

## Weather is WeatherKit, in both processes

The widget fetches its own strip (`WeatherFetcher.swift`, in the extension) and is the only writer
of `weather_cache`. The app fetches only the preview on the Weather screen, through the module
(`WeatherForecast.swift`), and never writes that key. City search is Apple Maps, also through the
module (`CitySearch.swift`). Nothing else is reached: no third-party API, no IP lookup, no `fetch`
from JavaScript, and `release.test.ts` fails if any of that comes back.

- **Both targets carry the entitlement, and both App IDs need the WeatherKit app service.** The
  service is a second switch in Certificates, Identifiers & Profiles, apart from the capability that
  automatic signing sets. Without it the build signs, installs and runs, and every WeatherKit call
  fails authentication (`WDSJWTAuthenticatorServiceListener.Errors Code=2` in the device log), so the
  widget sits on its cache forever. Suspect that before suspecting code.
- **The Apple Weather mark is required, not decoration.** WeatherKit's terms want the mark wherever
  its data is shown, plus a link to its other data sources. The widget draws the text form: the
  Apple logo (`\u{F8FF}`) and the Weather app's name in the app's language (Weather, Tempo,
  Tiempo, 天気), as Apple's own localized mark does. The Weather screen draws the mark and the link
  under the preview. Do not remove either.
- **No location permission, and no guessed city.** The user types a city. With none set, the widget
  shows its empty label and makes no call; there is no fallback place anywhere. Adding CoreLocation
  means a usage description in four languages, a privacy answer and a test change, on purpose.
- **WeatherKit's conditions are mapped twice, and the day zone is read twice.**
  `WeatherCondition.init(weatherKit:)` and `WeatherSnapshot.utcOffset(ofMidnight:)` in Swift draw
  the widget; `WEATHERKIT_BUCKETS` and `utcOffsetOfMidnight` in `src/domain/forecast.ts` draw the
  preview. `forecast.test.ts` reads the Swift table and runs the Swift suite's offset cases.
- **`Deadline.swift` is one file in two places**, `ios/SimplePhoneWidget/` and
  `modules/launcher-native/ios/`, byte-identical: the widget and the module cannot share a file.
  `release.test.ts` compares them. Change both or neither.
- **`WeatherCondition.swift`, `WeatherSnapshot.swift`, `WeatherSettings.swift` and `Deadline.swift`
  import only Foundation**, so `./scripts/test-weather` can compile them on the Mac, and the script
  refuses any other import. WeatherKit stays in `WeatherFetcher.swift`.
- **The refresh interval is a price.** The membership includes 500,000 WeatherKit calls a month for
  every user together, and each hourly widget refresh that fetches is one. See `docs/app-store.md`.

## The deep link scheme is `simplephonern`

Not `simplephone`. The old native Swift app owns that one and may still be installed on the same
device. Two apps registering the same scheme means iOS picks a winner arbitrarily.

Widget rows link to `simplephonern://open?u=<encoded target>`. The scheme string lives in FOUR
places that must agree, and only one of them decides whether a tap opens anything:

| Where | Role |
| --- | --- |
| `ios/SimplePhone/RelayRoute.swift`, `RelayRoute.scheme` | **the running parser.** `SceneDelegate.swift` hands every URL to `Relay.handle`, natively and before React Native, and `Relay.handle` only acts on `RelayRoute.decide` |
| `ios/SimplePhone/Info.plist`, `CFBundleURLTypes` | what the app registers with iOS |
| `ios/SimplePhoneWidget/DeepLink.swift` | what the widget rows link to |
| `app.json`, `expo.scheme` | feeds Expo Router |

The tested parser IS the running parser. `./scripts/test-relay-gate` compiles `RelayRoute.swift`
together with the widget's own `DeepLink.swift` and `LauncherApp.swift`, builds real widget links
for rows chosen to break the encoding, and checks that `decide` opens each one as the stored string
or not at all. That is why all three files, like `RelayGate.swift` and `RelayReturn.swift`, may
import only Foundation. The old JS mirror (`src/domain/deepLink.ts`) and the widget's unused
`DeepLink.target(from:)` had no callers and are gone.

### The relay opens only what the widget could link

Any web page or app can send `simplephonern://open?u=<anything>`. `RelayAllowance` in
`ios/SimplePhone/RelayRoute.swift` honours `u` only when it is, as an exact string, one of the
stored rows' `urlString` or one of the widget's bundled fallback rows, and never when it is this
app's own scheme. Anything else is not a relay: it goes on to Expo Router, lands on
`src/app/open.tsx`, and the app just opens.

Do not loosen it to a prefix or a scheme match: a configured `spotify://` must not vouch for every
Spotify deep link. Its copy of the fallback list is checked against `bundledDefaults.ts` by jest, and
the rule itself by `./scripts/test-relay-gate`.

A widget tap can never open a third-party app directly. Never put a third-party scheme in a widget
`Link` or `widgetURL`. See the relay story in `README.md`.

---

## Code rules

- **TypeScript strict.** No `any`, no `@ts-ignore`. `npx tsc --noEmit` must be clean before any
  commit.
- **No emojis anywhere.** Not in code, not in UI strings, not in commits, not in docs.
- **No AI attribution.** No tool credit, no "generated by" banners, no `Co-Authored-By` trailer, and
  no comment explaining that a file was written with assistance. That applies to code, comments and
  commit messages without exception. Prose in `README.md` and `docs/` may discuss AI as a **subject**
  when it is part of the story being told, because how this codebase was built is a real answer to
  why it looks the way it does. Subject, not signature: writing about the process is fine, stamping
  a credit on the output is not.
- **English everywhere.** Code, comments, commits, docs.
- **The bundled default app names are LOCALIZED, not fixed.** They live in
  `src/domain/bundledDefaults.ts` as a name per language per target, and they use the names Apple
  itself uses for those apps in each language, because a launcher row that does not read the way the
  home screen reads has to be translated in the user's head. Switching language renames only a row
  that still carries the OUTGOING language's default; anything the user renamed is theirs and never
  moves. The Swift mirror is English only, and the comment there explains why.
- **Comment WHY, not WHAT.** Obvious TypeScript should not be commented at all. The native files
  carry more, but there is a place for each kind and the code is only one of them:

  | Kind | Where it goes |
  | --- | --- |
  | An invariant that breaks something if ignored | **In the code**, short, at the line that would break it |
  | A platform fact that cost hours to learn | **`docs/native-notes.md`**, with a one-line pointer from the code |
  | A design tension and the option rejected | **`docs/native-notes.md`**, same |
  | What used to be there and why it was wrong | **The commit message**, and nowhere else |

  The last row is the one that inflates files. It is already in `git log`, and repeating it beside
  the code buys nothing while making the code harder to read.

  As a rough gauge, the native files sit around 40 percent comment. Well past that usually means
  narrative has leaked in from the last row.
- The `?? .standard` fallback in `ConfigStore.swift` and `LauncherNativeModule.swift` is
  intentional. Do not remove it. See the App Group story in `README.md`.

### Do not "fix" these

They look like bugs. They are faithful ports of deliberate behavior:

- `placeholder` uses `LauncherConfig.default` while `getSnapshot` uses `ConfigStore.load()`.
- `Timeline(policy: .never)` with no time-based refresh.
- Two rendering paths in `WidgetViews.swift` (`Link` does not work in `systemSmall`).
- Delete has no confirmation, on either of the two delete paths.
- A widget row tapped in the seconds after it was edited or deleted, while the widget still draws
  the old row, opens TSP rather than the old target. The relay checks the list as it is now; see
  `RelayAllowance`. Do not loosen the comparison to fix it.
- The Appearance screen has no Done button. Every edit commits live; swipe-down is the exit.
- "Choose from catalog" prefills the form only. It never adds or saves anything.
- Empty-state text uses the theme's font family but not the theme's size.
- The list has no separators.
- The weather widget has three labels and they are not interchangeable: "weather is off in TSP",
  "set your city in TSP", and "forecast unavailable" for a chosen city with nothing to draw for it.
  The first two fetch nothing. There is no stand-in city, even when the App Group cannot be read,
  and one city's cache is never drawn for another (`WeatherSettings.drawable`): right after a change
  of city, a failed fetch says "forecast unavailable" rather than showing the old city's week.
- The weather widget's days follow the zone WeatherKit cut them in, read off the dates it returns
  (`WeatherSnapshot.utcOffset(ofMidnight:)`). WeatherKit returns no time zone; do not "fix" it to
  the device's zone or to a zone looked up from the coordinates.
- Returning to a card **after ignoring the previous one** shows the phrase change. One paint cannot
  serve both the return and the next launch, and this is the chosen place to pay it. "Fixing" it by
  always keeping the line reintroduces a phrase that never changes. See `docs/native-notes.md`,
  "One paint, two audiences".

---

## Build and test

```bash
npm install
npx tsc --noEmit
npm test
./scripts/test-relay-gate && ./scripts/test-weather
cd ios && pod install && cd ..    # only after a JS dependency change
npx expo run:ios
```

**Debug does not link in this project** (`cannot link directly with 'SwiftUICore'`). Build Release
for a device, which is also what you want anyway: it embeds the JS bundle instead of tying the phone
to a running Metro.

```bash
xcodebuild -workspace ios/SimplePhone.xcworkspace -scheme SimplePhone \
  -configuration Release -destination 'platform=iOS,id=<udid>' \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  -derivedDataPath /tmp/tsp-dd build
```

The script phases run `node` from `NODE_BINARY`, which the gitignored `ios/.xcode.env.local`
overrides. Point it at `/opt/homebrew/bin/node`, never at a `Cellar/` path: `brew upgrade` deletes
that, and the build then fails in a Pods phase (`[RNDeps] Replace React Native Dependencies`).

`react-native-loupe` is a dev dependency and an on-device debug overlay. It is off unless asked for,
by mechanism rather than by reminder: the require sits inside a `process.env.EXPO_PUBLIC_LOUPE`
branch that Metro folds away before it collects the dependency graph, so an ordinary build carries
none of it.

```bash
EXPO_PUBLIC_LOUPE=1 npx expo run:ios --device <udid> --configuration Release
```

It sees the JavaScript side only. The relay runs in UIKit before React Native has a bridge, so none
of that traffic reaches its panels.

### Tests

`jest-expo`, in `src/**/__tests__/`. `npm test`, or `npm run test:watch`.

Everything worth testing here is a pure function, and the suite covers the
places where being wrong is SILENT rather than loud:

| Under test | What it costs to get wrong |
| --- | --- |
| `configStore` decoder | every app the user added, with no error |
| `switchLanguageItems` | every phrase the user wrote, with no undo |
| `parseQuoteCounts` | a settings screen crashing on a stale blob |
| App Group id and its keys, every copy | a widget frozen on the defaults, or counters stuck at zero |
| Release config (`release.test.ts`) | an upload refused, a review question, a widget version mismatch |
| Swift twins of TS data (fallback rows, empty label, WeatherKit conditions and glyphs, the weather mark) | a widget that disagrees with its preview |
| `parseForecast`, `parseSearch`, `parseResolve`, `parseAttribution` | a preview, a city search or an attribution that breaks on the answer that actually arrives |
| No retired hosts or ids, no `fetch` in `src/`, the WeatherKit entitlement (`release.test.ts`) | a third party back in the privacy answer, a suite or a log under an id nothing else uses, or a widget that can never authenticate |
| `WeatherSnapshot` and `WeatherCondition` (native) | a strip that names yesterday, shifts at the wrong midnight, or blanks after an update |
| `WeatherSettings.drawable` and `absence` (native) | another city's week drawn as yours, or "set your city" with weather switched off |
| `firstOf`, the deadline race (native) | a widget that hangs on a WeatherKit call, or a search that outlives its screen |
| `RelayGate` (native) | a pinned cover with no way out: a launcher that never launches |
| `RelayReturn` (native) | a missed phrase that cannot be recovered, or one offered forever |
| `RelayRoute` and `RelayAllowance` (native), widget link to target | an open redirect onto every other app, or a widget row that opens nothing or the wrong thing |

Rules that keep it useful:

- **Test the failure, not the happy path.** Almost every case in
  `configStore.test.ts` is malformed input, because malformed input is what
  actually reaches that code.
- **Prove the test bites.** Before trusting one that guards data, run it against
  the wrong implementation and watch it go red. `switchLanguageItems` has three
  plausible wrong versions and all three fail the suite.
- **No native calls.** `modules/launcher-native` and `expo-crypto` are mocked
  once in `jest.setup.ts`. They are also the only places a test could depend on
  the machine running it, since two of them read the host's locale and region.
- **Fixtures go through a decode.** A quote loaded from disk is never the same
  OBJECT as the bundled one it came from, so a fixture that reuses the bundled
  references passes tests that a real device fails.

`"types": ["jest", "node"]` in `tsconfig.json` is load-bearing: without it the
test globals do not resolve and `npx tsc --noEmit` fails on every suite.

### The two native suites

```bash
./scripts/test-relay-gate
./scripts/test-weather
```

`jest-expo` cannot load Swift and the app target has no XCTest bundle, so this
compiles the real `RelayGate.swift`, `RelayReturn.swift` and `RelayRoute.swift`,
plus the widget's `DeepLink.swift` and `LauncherApp.swift`, against
`scripts/relay-gate-tests.swift` and runs the cases. **`npm test` does not run
it.** Run it by hand whenever you touch the relay, the cover, the widget's
links or any of the rules.

**All five files may only ever import Foundation.** A single `import UIKit` in
any of them deletes the native half's only executable test, and nothing will
tell you. It is also why anything needing a window lives in `QuoteScreen` instead.

Time is always an argument here, never a wait: `durationElapsed(_:)` and
`consume(at:)` are called by hand, which is what keeps the cases deterministic.

`./scripts/test-weather` does the same for the weather widget: it compiles
`WeatherCondition.swift`, `WeatherSnapshot.swift`, `WeatherSettings.swift` and
`Deadline.swift` against `scripts/weather-tests.swift`. WeatherKit never runs
there; the fetcher hands `WeatherSnapshot.build` plain values and so do the
cases. The deadline cases are the only ones that use real time, tens of
milliseconds of it. Run it whenever you touch those files or the fetcher.

Both scripts check the Foundation-only rule before compiling. The Mac has
WidgetKit, SwiftUI and WeatherKit, so a stray import of any of them would still
build there; only UIKit would not. A script that trusted the compiler would
pass a file the rule forbids.

Full Xcode.app is required. Command Line Tools alone cannot build an iOS app.

**The simulator cannot test tap-to-open.** Third-party schemes fail there with
`LSApplicationWorkspaceErrorDomain` 115. Only `calshow://` and `photos-redirect://` resolve (and the
private `App-Prefs://`, which ships nowhere), so all four bundled defaults are dead. Tap-to-open is
only truly testable on a real iPhone.

Exercise the relay route without a widget. The relay opens only a configured row (see "The relay
opens only what the widget could link" above), so add Calendar from the catalog first:

```bash
xcrun simctl openurl booted 'simplephonern://open?u=calshow%3A%2F%2F'
```

Signed by the paid Unio Innovation team (`QLS3CMFZ92`), automatic signing. The free personal team
limits (7-day provisioning expiry, 10 App IDs, 3 devices) no longer apply; a development profile now
lasts a year.

### Releasing

`docs/app-store.md` is the release: the archive and export commands, `ios/ExportOptions.plist`, the
metadata, the privacy answers and the steps only the account owner can take. Two rules:

- **A version bump touches five places**: `MARKETING_VERSION` (or `CURRENT_PROJECT_VERSION`) in the
  app's and the widget's Debug and Release configurations, and `version` in `app.json`. The
  Info.plists read the build settings and must keep doing so. `release.test.ts` fails until all of
  them agree.
- **Never upload, submit or release without being asked.** Archiving and exporting locally is fine;
  anything that reaches App Store Connect is the owner's call.

A new permission-gated API (location, camera, contacts) needs its usage description, its privacy
manifest entry and its App Privacy answer in `docs/app-store.md`, together. The release test fails
on a usage description, on purpose, so that adding one is a decision rather than an accident.

---

## Git

This repo is a child of the **lifestyle** meta-repo and follows its conventions.

- **Default branch is `master`.**
- **Commit with `/life:commit`.** Do not hand-roll commit messages.
- **Conventional Commits**, English, imperative mood.
- **No emojis. No AI attribution. No `Co-Authored-By` trailer.** A commit message is the one place
  the "subject, not signature" carve-out above does not reach: it never mentions AI at all.
- **Never commit `.env`** or anything holding a secret.
- Do not commit or push without explicit approval. "Continue" is not approval to publish.
- `node_modules/`, `android/`, `ios/Pods/` and `ios/build/` are gitignored and must stay that way.
- **`ios/` is committed.** Do not add it to `.gitignore`.
- The global `~/.gitignore` ignores `src/` (a makepkg build dir on Arch). This repo un-ignores it
  with `!src/`. Do not remove that line: without it the entire app silently vanishes from commits.
