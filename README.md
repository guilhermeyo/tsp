# The Simple Phone (TSP)

A calm home-screen launcher for iPhone. Your apps become a list of names in plain text. No icons, no
badges, no grid. You tap a name, the app it points at opens. That is the whole product.

<p align="center">
  <img src="docs/screenshots/home.png" width="300" alt="Home screen: a weather strip above a list of app names in plain text">
</p>

<p align="center"><em>The home screen. Two widgets, no icons, no badges.</em></p>

## Why this exists

I wanted a dumber phone, not a different one. The stock home screen is a grid of coloured squares
competing for attention, and the apps I actually use every day are five of them. Everything else is
noise I scroll past.

There are paid apps that do this. I looked at one, decided the licence cost more than the idea was
worth to me, and noticed I would use maybe a third of what it shipped. So I built the third I wanted.

That is the honest origin: this is a personal tool that turned out to be worth publishing. It is
going to the App Store, and the source is here either way.

## Why React Native

This app was going to be Swift. The original version, in fact, was: there is a companion repo where
the whole thing is SwiftUI, and this is a rebuild.

I changed my mind because I wanted the exercise. My daily work is Ruby, Rails and React, and it had
been years since I wrote anything in React Native. I wanted to see what the framework had become
rather than what I remembered it being. Picking a real app with a real deadline, instead of a toy,
is the only way that question gets an honest answer.

The answer, so far: the JavaScript half is genuinely pleasant, and everything that touches the
system is still native. Which is why roughly a third of this repo is Swift, and why the widget was
never going to be anything else.

## The two halves

This is one Expo project that produces two things:

- **The Simple Phone**, an iOS app in React Native and TypeScript. It is the editor. Add apps,
  reorder them, delete them, change the type, set the weather city, write your own phrases.
- **SimplePhoneWidget**, a WidgetKit extension in SwiftUI. It is the product surface. The list that
  actually sits on your home screen, plus the weather strip.

They are separate processes that never talk to each other directly. The only channel between them is
a shared `UserDefaults` suite (an App Group) holding one JSON string. Most of the hard-won detail in
this README is downstream of that single fact.

## The app

The app is the editor, and it is deliberately boring. Everything it does ends as one JSON string in
a shared container that the widget reads.

<p align="center">
  <img src="docs/screenshots/hub.png" width="240" alt="Hub screen listing Apps, Weather, Phrases, Appearance and Language">
  <img src="docs/screenshots/apps.png" width="240" alt="Apps screen with a live preview above a reorderable list">
  <img src="docs/screenshots/phrases.png" width="240" alt="Phrases screen with the enable switch, durations and the attributed list">
</p>

<p align="center">
  <img src="docs/screenshots/weather.png" width="240" alt="Weather screen with a forecast preview, city search and unit toggle">
  <img src="docs/screenshots/language.png" width="240" alt="Language screen offering Portuguese, English, Spanish and Japanese">
</p>

The **Apps** screen puts a live preview of the widget directly above the list you are editing, so
reordering is a direct-manipulation act rather than a guess followed by a home-screen check.

The **Weather** strip is optional and asks for nothing. It never requests your location, and it
never guesses one: until you type a city, the widget says to set one. Apple Maps finds the city, and
what gets stored is a name and a pair of coordinates rounded to about a kilometre. The forecast is
Apple Weather, through WeatherKit, which the widget calls itself, in Swift. The Apple Weather mark
sits under the strip and under the in-app preview, with the link to its data sources on the Weather
screen, because WeatherKit's terms ask for both wherever its data is shown. Everything the app sends
goes to Apple through Apple's frameworks; there is no third-party service and no request from
JavaScript (`docs/app-store.md`, "App Privacy").

**Language** changes four things at once: the interface, the bundled app names, the bundled phrases,
and the weekday names in the weather widget. The bundled app names are localised rather than fixed,
because a launcher row that does not read the way your home screen reads has to be translated in your
head every time you look at it. Anything you renamed stays yours and never moves.

## The phrase between the taps

Tapping a widget row cannot open a third party app directly. iOS will not allow it. The tap has to
land in the host app first, which then forwards you on. That round trip is visible, and there is no
way to hide it.

So instead of apologising for the flash, the app fills it. Every hop shows a phrase, held for as long
as you choose, and then you arrive where you were going. A limitation of the platform became the one
moment of stillness in the launch.

Twenty phrases ship per language, each attributed, each drawn from that language's own tradition
rather than translated from English. You can add your own, and yours are never touched when you
switch languages.

**Touch the screen and the phrase stops.** The countdown freezes for as long as your finger is
there, and it commits you to nothing: lift it again and the clock carries on from where it stopped.

**Drag and it decides.** Down closes a ring at the top and the cover becomes yours, staying until
you say otherwise. Sideways, either way, closes a shorter ring and swaps the pause for a forward
arrow: lift, and you go to the app now instead of waiting the rest out. Whichever way you have
moved further is the one being asked for, and dragging back opens the ring again and takes the
promise back with it. Nothing happens until you lift.

From a cover that has stopped, the same sideways drag carries on to the app you picked, or the
button at the bottom leaves you here.

Distance rather than a timer, on purpose. A timed hold makes you commit before you know whether the
screen even heard you, and for the first fraction of a second it has not — see the dead window
below. A drag answers in the first millimetre, because the ring is following your thumb. The buzz
when you touch down says the same thing: if nothing buzzes, the press never arrived. Lift, press
again.

**Locking the phone does not lose your place.** Whatever the cover was doing when you were
interrupted is what it goes back to: a stopped one waits, and one that was still counting picks the
clock up where it left off.

The rule lives in `ios/SimplePhone/RelayGate.swift` and is the one native thing here with its own
test suite.

Holding is a race you can lose, and losing it is normal. iOS delivers no touch at all to the app for
roughly the first 400 milliseconds of a widget tap: the phrase you are looking at in that stretch is
a snapshot the system is replaying, and your finger belongs to the home screen. Measured across
eleven real taps, the earliest touch the app ever saw was 420ms in. The duration you pick is counted
from when touches actually start arriving, so the number means what it says, but a thumb that lands
on reflex is still too early.

**So the line waits for you.** Miss it, and the `TSP` breadcrumb iOS puts in the status bar brings
back the phrase you did not finish, with how many times it has come up and a way into the app.
Drag sideways to carry on to the app you were headed for, and you can bounce between the two as long
as you like. Copy the line, or share it as an image drawn without the count and without the button:
just the phrase, who said it, and a small wordmark.

Pinning the cover earns the same treatment. A line worth stopping for is a line worth coming back to.

The rule for when that card is offered lives in `ios/SimplePhone/RelayReturn.swift`, next to the gate
and tested the same way.

## Project layout

```
app.json                  JS-side config only: scheme, name, router, build properties.
ios/                      the Xcode project. TWO TARGETS. COMMITTED SOURCE, not output.
  SimplePhone/            the app target: AppDelegate, SceneDelegate, Info.plist, the relay.
  SimplePhoneWidget/      the WidgetKit extension: launcher list, weather, timeline provider.
modules/launcher-native/  a local Expo module in Swift. The config bridge.
src/
  app/                    screens (expo-router).
  components/             shared views.
  domain/                 pure logic: quotes, bundled defaults, the forecast and city search.
  i18n/                   four languages, interface strings included.
  store/                  the config store and the JSON contract with Swift.
  theme/                  fonts and sizing tables.
docs/native-notes.md      the teaching document for the native half.
docs/app-store.md         the release: metadata, privacy answers, what is left to do by hand.
scripts/                  the two native test runners, and brand asset generation.
AGENTS.md                 the rules file. Read it before writing code here.
```

Two things about this layout are unusual and deliberate:

**`ios/` is committed source, not generated output.** That is the opposite of a default Expo project.
It is why `npx expo prebuild` must never run here, and it has its own section below.

**The widget is Swift and always will be.** WidgetKit has no JavaScript runtime. There is no version
of this where the home-screen surface is written in TypeScript, and no library that changes that.
Also below.

## Technical decisions, in one list

Each of these has a full section further down explaining the reasoning and what breaks if you get it
wrong. They are the parts worth reading before changing anything.

| Decision | Short version |
| --- | --- |
| Widget in SwiftUI | WidgetKit runs no JS. Not a preference, a constraint. |
| Bare project | `ios/` is committed. `prebuild` would delete it without asking. |
| The relay | A widget tap goes to the host app first, then forwards. Nothing avoids this. |
| Own URL scheme | `simplephonern`, not `simplephone`, so the Swift original can coexist. |
| Relay allowance | A relay opens only a row the user configured or a bundled fallback, never whatever a link carries. |
| Config as a JSON string | Never object bridging. Bridging coerces `true` to `1` and Swift then throws away every app you added, silently. |
| App Group id in five files | Byte identical in both entitlements, or signing fails with an unrelated error. Equal in three Swift files too, which a test checks. |
| Widget `kind` string frozen | Renaming it blanks every widget already placed, permanently, with no migration API. |
| WeatherKit in both processes | The widget fetches its own strip; the app fetches its preview. Both are entitled, and both App IDs need the WeatherKit app service. |

## Tests

`npx tsc --noEmit` and `npm test` both have to be clean before anything is called done. TypeScript is
strict, with no `any` and no `@ts-ignore`. The native half has two suites of its own that `npm test`
cannot run, `./scripts/test-relay-gate` and `./scripts/test-weather`, which compile the real Swift
files on the Mac.

There are 439 jest tests, and the suite has an opinion about what deserves one. Everything worth testing
here is a pure function, and the coverage concentrates on the places where being wrong is
**silent** rather than loud:

| Under test | What it costs to get wrong |
| --- | --- |
| the config decoder | every app you added, with no error anywhere |
| language switching | every phrase you wrote, with no undo |
| a widget link, encoded by the widget and decided by the app (native) | a widget tap that opens nothing, or the wrong thing |
| quote stats parsing | a settings screen that crashes on a stale blob |
| the App Group id and its keys, every copy | a widget frozen on the defaults, or counters stuck at zero, while the app looks fine |
| the release config: bundle ids, versions, signing, entitlements, privacy manifests, no retired hosts or ids | an upload refused, or a review question, weeks later |
| the Swift twins of TypeScript data, WeatherKit's conditions included | a widget that disagrees with the preview drawn of it |
| the forecast, the day boundaries and the cache (native) | a strip that names yesterday, or blanks after an update |

Three rules keep it useful:

- **Test the failure, not the happy path.** Almost every case in the decoder suite is malformed
  input, because malformed input is what actually reaches that code.
- **Prove the test bites.** Before trusting one that guards data, run it against a wrong
  implementation and watch it go red. The language switcher has three plausible wrong versions, and
  all three fail the suite.
- **Fixtures go through a decode.** A quote loaded from disk is never the same object as the bundled
  one it came from, so a fixture that reuses bundled references passes tests a real device fails.

## Roadmap

- **App Store submission.** The build is ready, archives for App Store Connect, and fetches its
  weather from WeatherKit on a real iPhone. What remains is account work: publishing the site
  (https://tsp.unio.dev.br, with `/support/`, `/privacy/` and `/terms/`, from `risecode/tsp-site`),
  the app record and the upload. `docs/app-store.md` has the metadata in English and Portuguese, the
  privacy answers, the screenshots and every step.
- **Phrase surface as a place for a sponsor slot.** The hop already holds your attention for a
  second; if this ever carries advertising, that is where it goes, and a paid tier removes it. Not
  built, not decided, written down so the intent is public.
- **More languages**, if people want them. The interface, the bundled app names and the phrase
  catalogue are all localised already, so adding one is data, not code.

## Contributing

Suggestions are welcome, including "this is the wrong way to do it". Open an issue before a large
pull request so we can agree on the shape first.

Two things to read before writing code:

- **`AGENTS.md`** is the rules file. It lists the four ways to silently destroy user data in this
  codebase, and every one of them has already happened once.
- **`docs/native-notes.md`** explains the native half: WidgetKit lifecycle, `TimelineProvider`, what
  an Expo local module actually is, and what "bare vs CNG" means.

House style: English everywhere, Conventional Commits, no emojis. Comment the native side
generously and obvious TypeScript not at all. The point of the Swift in this repo is to be readable
by someone learning it.

## License

MIT. See [LICENSE](LICENSE).

You can read it, fork it, learn from it and ship your own. The App Store build is mine to publish,
and the source is yours to use.

---

## Why the widget is still SwiftUI

This is the first question anyone asks, so it goes first.

**A widget extension has no JavaScript runtime.** Not a slow one, not a limited one. None.

A WidgetKit widget is not a live app view. Your extension process is woken by the system, asked to
produce a *timeline* of entries, renders a SwiftUI view tree for each one, and is then killed. The
system archives that rendered tree and draws it on the home screen whenever it likes, with your
process long dead. The thing on your home screen is not running code. It is a picture of a view
hierarchy that the system knows how to re-lay-out and re-tint.

There is nowhere in that lifecycle to boot Hermes, connect to Metro, or run a React reconciler. No
bridge exists. No JSI host object exists. The extension gets a few seconds of CPU, must hand back a
finished view tree, and dies. So the widget is Swift, and it will stay Swift.

### What about `expo-widgets`?

`expo-widgets@57.0.9` exists and has been first-party stable since SDK 56. It is a real solution and
it works. What it actually does is let you *author* widget UI in TypeScript through
`@expo/ui/swift-ui`, which is then translated into a SwiftUI view tree at build time. Your
TypeScript is not running inside the extension either. It is a description that gets compiled down.

There is no documented escape hatch for dropping in your own Swift when the abstraction runs out.
That makes `expo-widgets` the right tool if the goal is to ship a widget, and the wrong tool if the
goal is to understand WidgetKit. This project's goal is the second one, so the widget is hand-written
Swift in a target this repo owns.

---

## This is a bare project

**`ios/` is source. It is committed. You edit it, in Xcode, by hand.**

That is a deliberate choice and it is the opposite of the Expo default. Worth understanding, because
almost every Expo tutorial you will find assumes the other model.

### Bare vs CNG, in one table

Expo has two ways to own the native project. Modern docs call them "with CNG" and "without CNG";
older docs call them "managed" and "bare".

|                        | CNG (Expo's default)                  | Bare (this project)             |
| ---------------------- | ------------------------------------- | ------------------------------- |
| `ios/`                 | generated, gitignored                 | committed, hand-edited          |
| Source of truth        | `app.json` + config plugins           | the Xcode project itself        |
| Add a native target    | a config plugin writes the pbxproj    | you add it in Xcode             |
| Icon, splash, Info.plist | `app.json`                          | Xcode, by hand                  |
| `npx expo prebuild`    | the normal workflow                   | **forbidden — it would wipe `ios/`** |
| Upgrading Expo / RN    | regenerate and move on                | manual native merge             |

CNG buys cheap upgrades at the cost of never really seeing the native project. Bare costs you the
upgrade path and hands you the thing itself.

### Why bare here

Two reasons, and the second is the load-bearing one.

1. **Learning.** The point of this rebuild was to understand the native side. Under CNG the Xcode
   project is a black box that a plugin regenerates; you learn the plugin's config format, not
   Xcode. Here you can open `SimplePhone.xcodeproj`, see two targets, see the embed phase that puts
   the `.appex` inside the app, and change any of it.
2. **One less fragile dependency.** Getting a hand-written Swift extension into a CNG project needs
   `@bacons/apple-targets`. That package generated the target in this repo originally and it worked,
   but it is a single-maintainer project whose pbxproj writer (`@bacons/xcode`) is still
   `1.0.0-alpha.32`, whose docs site returns HTTP 410, and whose SDK 57 support was unverified until
   this project tested it. Under bare it is not a dependency at all — it did its job once and was
   removed. The generated target it produced is now just part of the committed project.

### The rule

```bash
npx expo prebuild        # NEVER. It clears and regenerates ios/ by default as of
                         # SDK 57 (@expo/cli PR #47209), with no prompt.
```

Everything else is normal:

```bash
cd ios && pod install    # fine, and required after changing JS dependencies
```

`pod install` only rewrites `Pods/` and the workspace. It does not touch `SimplePhone.xcodeproj`.

`app.json` still exists and still configures the JavaScript side (scheme, name, Expo Router,
`expo-build-properties`). What it no longer does is drive the native project. If you change
`ios.bundleIdentifier` or `ios.entitlements` there, **nothing happens** — those values were baked
into the Xcode project when it was generated, and Xcode is now the only place they live.

### Layout

```
ios/
  SimplePhone.xcodeproj/     the project. Two targets. COMMITTED.
  SimplePhone/               the app target: AppDelegate, SceneDelegate, Info.plist, entitlements.
  SimplePhoneWidget/         the widget extension: Swift, Info.plist, entitlements.
  Podfile / Podfile.lock     COMMITTED. Pods/ is not.
modules/launcher-native/     local Expo module (Swift). Autolinked by CocoaPods.
src/                         the React Native app.
```

`ios/SimplePhoneWidget/` is a `PBXFileSystemSynchronizedRootGroup` — an Xcode 16+ synchronized
folder. Any `.swift` file you drop in there joins the target automatically, with no pbxproj edit.
`Info.plist` and the entitlements are excluded from compilation by a membership exception.

---

## The relay story

**A widget tap can never open a third-party app.** This is not a limitation of this project, of
Expo, or of SwiftUI. It is iOS. When you tap a widget, the system launches the widget's *own host
app* and hands it the URL. Put `whatsapp://` in a widget `Link` and the tap silently does nothing.

So the widget links at itself and asks the app to finish the job:

```
Widget row  ->  simplephonern://open?u=whatsapp%3A%2F%2F
                          |
                          v
          iOS launches Simple Phone with that URL
                          |
                          v
  SceneDelegate hands it to Relay, BEFORE React Native starts
                          |
                          v
  RelayAllowance: is whatsapp:// a row the widget could have linked?
                          |
                          v
  the cover goes up, then UIApplication.open("whatsapp://")  ->  WhatsApp opens
```

**The flash is expected.** Simple Phone genuinely launches, for real, on every widget tap. You will
see it for a fraction of a second before the target app takes over. There is no way around it and no
API to suppress it. Do not treat it as a bug to fix.

### Only what the widget could have linked

The relay is a URL scheme, so anything can call it: a link on a web page, another app. The prompt
the user answers then names this app, not whatever `u` points at, and an unexamined relay would
open any other app's deep link on their behalf, the Shortcuts runner included.

So `RelayAllowance` (in `ios/SimplePhone/RelayRoute.swift`, tested by `./scripts/test-relay-gate`)
honours a target only if it is one of the user's configured rows, compared as the exact stored
string, or one of the widget's bundled fallback rows, which is what it renders before any config
exists. It also refuses this app's own scheme. A refused relay is not an error: the URL goes on to
Expo Router like any other, lands on `src/app/open.tsx`, and the app simply opens.

The consequence for testing by hand: a relay URL typed into `simctl` has to name a row that is
actually in the list.

### The scheme is `simplephonern`, not `simplephone`

The old native Swift app owns `simplephone` and may still be installed on the same device. When two
installed apps register the same URL scheme, iOS picks a winner arbitrarily and does not tell you
which. So this port registers `simplephonern` and the two coexist cleanly. If you ever delete the
old app for good and want the shorter scheme back, changing it means changing `app.json`,
`Info.plist`, `ios/SimplePhoneWidget/DeepLink.swift` and `ios/SimplePhone/RelayRoute.swift` together
(the native suite fails if the last two disagree), and every already-placed widget keeps pointing
at the old scheme until its timeline is reloaded.

### The SwiftUI asymmetry: `Link` vs `widgetURL`

`ios/SimplePhoneWidget/WidgetViews.swift` has two rendering paths that look like they could be one. They
cannot:

- **`systemMedium` and `systemLarge`** wrap each row in a SwiftUI `Link`, so each row opens its own
  target. Taps that land on the padding or the gaps between rows fall through to a plain host-app
  launch, because those layouts deliberately set no `widgetURL`.
- **`systemSmall` ignores `Link` entirely.** WidgetKit routes taps in the small family through
  `widgetURL` only. That is why `smallView` shows exactly one app (`apps.first`) and makes the whole
  surface tappable with `.widgetURL(...)`.

You get **one** `widgetURL` per widget and it covers the entire surface. Adding one to the list
layout would shadow the per-row `Link`s. Unifying the two paths under `Link` would produce a small
widget that opens Simple Phone and stops there.

### Failure used to be a silent no-op. It is an alert now.

If the target app is not installed, the open fails and `AppDelegate.presentFailure` shows a
localized alert built from the `relay` block in `quotes.json`.

The original swallowed it: a row for an app you do not have simply did nothing, which is
indistinguishable from opening the wrong app or from a scheme Apple changed, and costs hours to
diagnose. The copy comes from a bundled resource rather than a JS catalog because this runs on a
cold launch where React Native may have no bridge yet.

This is faithful to the original `URLRelay.swift`, which had the same empty failure branch and a
`TODO` about falling back to an App Store listing. It is a known gap carried forward on purpose. If
you decide to fix it, fix it deliberately and update this section. Do not "fix" it by accident while
tidying up a `catch` block.

---

## The App Group story

```
App Group id:      group.br.dev.unio.tsp
UserDefaults key:  launcher_config
Value:             one JSON string (UTF-8)
Signing team:      Unio Innovation Ltda (QLS3CMFZ92)
```

An App Group is a shared container: a `UserDefaults` suite (and a shared filesystem directory) that
two signed binaries from the same team are both entitled to read and write. It is the only channel
between the app and the widget. There is no IPC, no notification, no shared memory. The app writes
JSON, calls `WidgetCenter.reloadAllTimelines()`, and the extension reads that JSON the next time the
system wakes it.

### The ids, and how they got here

Every id is under `br.dev.unio`, the publisher's domain (`unio.dev.br`) reversed: the app is
`br.dev.unio.tsp`, the widget `br.dev.unio.tsp.widget`, the group `group.br.dev.unio.tsp`. Everything
before them was development-only, and nothing was ever published under any of it:

1. **Free personal team (`2L3TMGME4A`), until November 2026.** The app was
   `com.guilherme44.simple-phone-rn` and shared `group.com.guilherme44.simple-phone` with the old
   Swift app on purpose, so a phone carrying that app's data kept it.
2. **Unio team, development.** Signing moved to the paid Unio Innovation team, which ends the 7-day
   expiry. App Group ids are globally unique and belong to the team that registered them, so Unio
   could not claim the old group: Apple answers "An Application Group with Identifier
   'group.com.guilherme44.simple-phone' is not available". The group became
   `group.com.guilherme44.tsp` and the bundle ids `com.guilherme44.tsp` and its `.widget`.
   (`group.com.guilherme44.simple-phone-rn` was registered for an hour on the way and never held
   any data.)
3. **Unio team, final, December 2026.** Before the first upload, the last moment a bundle id can
   still change, everything moved under the publisher's domain. After an upload the bundle id is
   permanent.

No code here opens any of the old groups: a process can open only the groups it is signed with. The
suite's keys (`launcher_config`, `quote_stats`, `weather_cache`) and the JSON never changed, so each
move was a copy of one plist.

### Moving a phone to a new group

A new bundle id is a new app: it installs beside the old one, not over it, and placed widgets belong
to the app that installed them. A new group is a new, empty container. On a phone with an older
build:

1. Copy the old group's `Library/Preferences/<old group>.plist` off the phone with
   `xcrun devicectl device copy from --domain-type appGroupDataContainer`.
2. Install the new build and, **before its first launch**, copy that file into the new group as
   `Library/Preferences/group.br.dev.unio.tsp.plist` (`device copy to`, same domain type). Copy it
   back once to see it arrived. Before the first launch, nothing has cached the empty suite yet.
3. Launch, check the apps, the language and the city, and place the widgets again from the new app.
4. Uninstall the old app. Uninstalling the last app in a group deletes that group's container,
   which is why step 1 comes first.

iOS also refuses to install a build from one team over the same bundle id from another (the
application-identifier prefix is the team's). That bit the move off the free team; no free-team
build ever carried the final ids, so it cannot bite again.

### Byte-identical in two plists, equal in three Swift files

The group id must match exactly in the two entitlements. A stray space fails signing,
usually with a message that does not mention the group at all:

- `ios/SimplePhone/SimplePhone.entitlements`
- `ios/SimplePhoneWidget/SimplePhoneWidget.entitlements`

Both are plain plists in the Xcode project. (`app.json` also lists the group under
`expo.ios.entitlements`, but that is now inert documentation: nothing reads it, because this project
does not run prebuild.) Verify the two that matter:

```bash
plutil -p ios/SimplePhone/SimplePhone.entitlements
plutil -p ios/SimplePhoneWidget/SimplePhoneWidget.entitlements
```

Both must print the same dictionary: the WeatherKit entitlement and the single-element group
array. The two files are byte-identical, and a test holds them to that.

The id is also a Swift literal in `ConfigStore.swift` (the widget), `QuoteCatalog.swift` (the app)
and `LauncherNativeModule.swift` (the Expo module). A drift there is worse than a stray space in a
plist, because nothing fails: the build signs, runs, and the widget stops seeing the app.
`src/store/__tests__/appGroup.test.ts` compares all five, and counts the copies of `launcher_config`
and `quote_stats` the same way. Why they are not one shared constant is in
`docs/native-notes.md`, "App Groups from the native side".

### The free-team history, told honestly

History now: the app is signed by the Unio team, so none of this applies to current builds. It stays
because it is the only first-hand record here of a free team signing App Groups.

This repo's `AGENTS.md` asserted for a long time that a free Apple personal team **cannot** sign App
Groups on iOS, and that device signing fails outright. Both `entitlements:` blocks in the old
`project.yml` were commented out for that reason.

That was re-tested on **2026-08-12** with Xcode 26.6 against team `2L3TMGME4A`, and it did not
reproduce. The developer portal issued **both** provisioning profiles carrying
`com.apple.security.application-groups`, and the team's fetched capability manifest lists
`APP_GROUPS` with `XCODE_FREE_PROGRAM` among its `validTeamTypes`.

Status, stated precisely:

- **Verified:** profile issuance for both targets, and shared-container creation in the simulator.
- **Not verified:** installing and launching on a physical iPhone with a genuinely shared container.
  The test phone was locked and `devicectl` failed with `kAMDMobileImageMounterDeviceLocked`. Five
  minutes with an unlocked device settles it.
- **Unknown:** whether this is a deliberate Apple policy change, an account-specific quirk, or
  something Apple could revert. No announcement and no dated third-party report was found. Most
  published guidance still says the opposite.

### The fallback, and why it must stay

`ios/SimplePhoneWidget/ConfigStore.swift` reads:

```swift
UserDefaults(suiteName: AppGroup.id) ?? .standard
```

`modules/launcher-native/ios/LauncherNativeModule.swift` does the same. If the App Group is
unavailable, both sides silently fall back to their own private `UserDefaults`, which are *not*
shared. The result:

- The app looks completely fine. You add apps, they persist, they come back after a relaunch.
- The widget reads an empty suite and renders `BundledDefaults` forever.
- **Neither side can detect this.** There is no error, no exception, no log line. A missing
  entitlement and an empty-but-present suite are indistinguishable from inside the process.

So if the widget shows the four stock English entries while your app shows your own list, do not
debug the JSON. Check the entitlements first. And do not delete the `?? .standard` fallback: without
it the app crashes on a signing tier where it would otherwise work.

### Free personal team costs (no longer apply)

These held while the app was signed by `2L3TMGME4A`. Under the Unio team a development profile lasts
a year, and the App ID and device limits are the paid program's.

- **7-day provisioning expiry.** The app stopped launching roughly weekly. The fix was rebuild and
  reinstall, not a code change.
- **10 App IDs total**, and app plus widget consumed **two slots per cycle**.
- **3 registered devices.**

---

## Data compatibility

The JSON is the contract. It is what the old Swift app wrote, and it is unchanged.

```json
{
  "apps": [
    { "id": "550e8400-e29b-41d4-a716-446655440000", "name": "whatsapp", "urlString": "whatsapp://" }
  ],
  "theme": {
    "isDark": true,
    "font": "monospaced",
    "alignment": "center",
    "size": "large"
  }
}
```

Every enum value is the **lowercase Swift case name, verbatim**:

| Field       | Values                                        |
| ----------- | --------------------------------------------- |
| `font`      | `monospaced`, `system`, `rounded`, `serif`    |
| `alignment` | `leading`, `center`, `trailing`               |
| `size`      | `small`, `medium`, `large`, `extraLarge`      |

`extraLarge` is camelCase. Theme defaults are `isDark: true`, `font: "monospaced"`,
`alignment: "center"`, `size: "large"`.

Point sizes are two different tables and mixing them is a real bug that looks like a design choice:

| `size`       | Widget (and the in-app preview) | In-app list rows |
| ------------ | ------------------------------- | ---------------- |
| `small`      | 20                              | 17               |
| `medium`     | 28                              | 22               |
| `large`      | 36                              | 28               |
| `extraLarge` | 44                              | 34               |

### Upgrading in place, with no migration step

The old Swift app wrote `JSONEncoder` output, so the stored value was a `Data`. This port writes a
UTF-8 `String`, because JavaScript owns the exact bytes it produces. Two different `UserDefaults`
value types under the same key.

`ConfigStore.rawData()` reads both, legacy first:

```swift
private static func rawData() -> Data? {
    if let d = defaults.data(forKey: key) { return d }                        // old Swift app
    if let s = defaults.string(forKey: key) { return s.data(using: .utf8) }    // this app
    return nil
}
```

So a value copied over verbatim from the old container loads whichever form it is in, which matters
now that the App Group changed: `Data` from the old Swift app, a String from a free-team build of
this one. Open the app once and the first save rewrites the key as a String from then on. No
migration code, no version field, no one-shot upgrade path to maintain.

### Never write config through an object-bridging API

This is the single most destructive mistake available in this codebase, so it gets its own warning.

**Always `JSON.stringify` a plain object and hand the native side a string.** Never pass an object
across the bridge and let something serialize it for you (this includes
`@bacons/apple-targets`' bundled `ExtensionStorage.setObject`, which is exactly why this project
does not use it).

The failure chain, in order:

1. Object bridging round-trips through `JSONSerialization` and coerces the JS boolean `true` into
   the number `1`.
2. Swift's `decodeIfPresent(Bool.self, forKey: .isDark)` **throws** `typeMismatch`. It returns `nil`
   only for absent or null keys, never for a key of the wrong type.
3. The throw escapes `Theme`'s otherwise resilient `init(from:)`.
4. `ConfigStore.load()`'s `try?` swallows it and returns `.default`.
5. **The entire config resets.** Every app the user added is gone.

No error is logged anywhere. The user just opens the widget one day and finds four English
defaults. Do not make it possible.

---

## Build and run

```bash
npm install
npx tsc --noEmit                      # strict; must be clean
cd ios && pod install && cd ..        # after any JS dependency change
npx expo run:ios                      # simulator

# NEVER run `npx expo prebuild` — ios/ is committed source, and prebuild
# clears and regenerates it by default. See "This is a bare project".
```

For a device build, use Release. Debug does not link in this project
(`cannot link directly with 'SwiftUICore'`), and Release embeds `main.jsbundle`, so the phone runs
with no Metro:

```bash
xcrun devicectl list devices          # note the UDID; the phone must be UNLOCKED
xcodebuild -workspace ios/SimplePhone.xcworkspace -scheme SimplePhone \
  -configuration Release -destination 'platform=iOS,id=<UDID>' \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  -derivedDataPath /tmp/tsp-dd build
xcrun devicectl device install app --device <UDID> \
  /tmp/tsp-dd/Build/Products/Release-iphoneos/SimplePhone.app
```

Signing is automatic under team `QLS3CMFZ92`. `-allowProvisioningUpdates` lets `xcodebuild` create
or renew both profiles, and `-allowProvisioningDeviceRegistration` adds a new phone to the team.

The product is still called `SimplePhone.app`: the Xcode project, its targets and folders keep the
old name, and only the bundle ids and the name under the icon changed.

For the App Store, archive and export instead; the commands, `ios/ExportOptions.plist` and how to
bump the version are in `docs/app-store.md`.

If a Pods script phase such as `[RNDeps] Replace React Native Dependencies` fails, check
`ios/.xcode.env.local` (gitignored) first. It overrides `NODE_BINARY`, and a path into Homebrew's
`Cellar/` disappears on the next `brew upgrade`. `/opt/homebrew/bin/node` survives upgrades.

Full Xcode.app is required. Command Line Tools alone cannot build an iOS app: no iOS SDK, no
signing.

### The simulator is not enough

The simulator has no third-party apps installed, and it cannot install them. Tapping a row that
points at a real app fails with `LSApplicationWorkspaceErrorDomain` error 115.

All four bundled defaults are **dead in the simulator**:

| Default    | URL                     | Simulator |
| ---------- | ----------------------- | --------- |
| mensagens  | `ichat://`              | fails     |
| whatsapp   | `whatsapp-consumer://`  | fails     |
| waze       | `waze://`               | fails     |
| música     | `music://`              | fails     |

Only `calshow://` and `photos-redirect://` (and the private `App-Prefs://`, which ships nowhere)
actually resolve there. So the simulator is fine for layout, theming, navigation and persistence,
and useless for confirming that tap-to-open works. **Tap-to-open is only truly testable on a real
iPhone.**

You can still exercise the relay route itself without a widget. Add Calendar from the catalog
first, because the relay only opens a configured row:

```bash
xcrun simctl openurl booted 'simplephonern://open?u=calshow%3A%2F%2F'
```

### Widget-specific testing

Widgets do not hot-reload and do not appear on the simulator home screen until the extension has
been built and embedded at least once. After changing Swift under `ios/SimplePhoneWidget/`, rebuild the
app, then remove and re-add the widget if the gallery still shows a stale preview. If the widget
renders but never updates, the suspect is the App Group, not the timeline: see the fallback section
above.

---

## Verified build facts

Everything here was confirmed on this machine, not inferred from documentation.

| Thing                      | Version / status                                    |
| -------------------------- | --------------------------------------------------- |
| Expo SDK                   | 57.0.12                                             |
| React Native               | 0.86.2                                              |
| React                      | 19.2.3                                              |
| Native workflow            | bare — `ios/` committed, no prebuild                |
| TypeScript                 | 6.0.3                                               |
| Xcode                      | 27.2 (27B52)                                        |
| CocoaPods                  | 1.17.0, via Homebrew at `/opt/homebrew/bin/pod`     |
| Node / npm                 | 26.13.1 / 11.20.0                                   |
| Signing                    | Unio Innovation Ltda, `QLS3CMFZ92`, automatic       |
| Release device build       | builds from the command line, embeds `main.jsbundle` |

The last two rows were checked again on **2026-12-02**, with the final ids: `xcodebuild` registered
`br.dev.unio.tsp` and its widget, issued both development profiles with `group.br.dev.unio.tsp` and
WeatherKit, and `codesign -d --entitlements -` shows that group and team on both the app and
`PlugIns/SimplePhoneWidget.appex`.

The first such build crashed at launch on the device: Xcode 27's SDK requires the UIScene lifecycle
(`docs/native-notes.md`, "The scene lifecycle"). With it adopted, a Release build launches on the
iOS 27.2 simulator, and the same build without the scene manifest reproduces the device crash there.
The launch on the device is confirmed. A real widget tap remains to be checked.

The App Store build (`br.dev.unio.tsp` 1.0.0 (1)) archives and exports for App Store Connect from
the command line, signed for distribution by the Unio team; see `docs/app-store.md`, "Verified".

**A widget extension was confirmed to build, embed and launch on this exact stack**, first under CNG
and then again after the conversion to bare. `@bacons/apple-targets` issue #194 ("Adding a Widget
Extension breaks React Native 0.83 framework embedding", the
`dyld: Library not loaded: @rpath/ReactNativeDependencies.framework` crash at launch) **did not
reproduce** on RN 0.86. That was the single risk that could have killed the approach, and it is
retired — and now moot, since the package is gone.

How this project got here, because the history explains the layout:

1. Scaffolded on CNG with `@bacons/apple-targets` 5.0.0, which generated the widget target.
2. Verified: tsc clean, prebuild clean, app and widget build, embed and launch.
3. Converted to bare: `ios/` committed, the widget moved from `ios/SimplePhoneWidget/` into
   `ios/SimplePhoneWidget/`, four pbxproj paths rewritten, the package uninstalled, `pod install`
   re-run.
4. Re-verified: same build, same launch, same rendering, with no Expo plugin involved.

Two things that are still true and worth knowing:

- CocoaPods is still required. SDK 57 has not moved to SwiftPM. CocoaPods goes read-only in December
  2026, which is not a blocker today but is a reason not to architect around Podfile customizations.
- Being bare means Expo SDK upgrades are a manual native merge. Budget real time for them, and read
  Expo's upgrade notes for the native diffs rather than assuming JS-only changes.

---

## App Store risk

**`App-Prefs://` is gone from everything that ships.** It is a private URL scheme and a documented
Guideline 2.5.1 rejection trigger. It was a fifth bundled default; there is no public scheme for
the Settings root, so the row was removed rather than replaced, and a test fails if any string
literal in `src/`, `ios/` or `modules/` names it again. A row a user added themselves is their data
and keeps working. The only public substitutes would have been:

- `UIApplication.openSettingsURLString`, which opens **this app's** settings page, not the Settings
  root.
- `UIApplicationOpenDefaultApplicationsSettingsURLString` (iOS 18.3+), which opens the Default Apps
  page.

Neither is the Settings root. There is no public API for that, on purpose.

`calshow://` and `photos-redirect://` are still in the catalog, never in the defaults. They are
undocumented rather than private, and launchers on the store use them; if a review objects, deleting
those two entries is the whole fix.

**Weather attribution.** WeatherKit's terms require the Apple Weather mark and a link to its data
sources wherever its data is shown. Both are on the Weather screen, and the mark is under the
widget's strip; `docs/app-store.md` has the reasoning and the one rejection on record.

Two more exposures inherent to the genre:

- **Guideline 4.2, minimum functionality.** A launcher that only opens other apps is a thin app by
  Apple's standard. The widget is the argument that it is not.
- **The host-app flash** on every widget tap is visible on every launch. It is unavoidable (see the
  relay story) but a reviewer may read it as a bug.

---

## Where to look next

- **`docs/native-notes.md`** is the teaching document. WidgetKit lifecycle, `TimelineProvider`, what
  an Expo local module actually is, why `Function` is synchronous and `AsyncFunction` is not, App
  Groups, and what "bare vs CNG" means in 2026.
- **`AGENTS.md`** is the rules file for anyone (human or agent) writing code here.

One suggestion, not run and not installed:

```bash
npx skills add EvanBacon/expo-apple-targets/tree/main/skills/apple-targets
```

That pulls in 45+ per-extension reference documents, including `widget.md`. It is the best WidgetKit
material in the Expo ecosystem, and it is worth reading before touching `ios/SimplePhoneWidget/`. Ignore its config-plugin instructions: this project no longer uses that package.
