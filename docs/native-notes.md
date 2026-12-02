# Native notes

Teaching notes for the two native halves of this project: the WidgetKit extension in
`ios/SimplePhoneWidget/`, and the local Expo module in `modules/launcher-native/`. Part 5 covers what
both of them do with WeatherKit and Apple Maps.

The audience is someone comfortable with TypeScript who has not written iOS code recently, or an
agent that needs to change one of these files without breaking the other. The README covers *what
the contracts are*. This file covers *why the native code is shaped the way it is*.

---

# Part 1: WidgetKit

## The mental model

The wrong model, and the one every web developer starts with: "the widget is a small view of my app
that stays on screen and updates."

The right model: **the widget is a slideshow your app pre-renders, and the system decides when to
advance it.**

Your extension process is not alive while the widget is on screen. The system wakes it, asks a
question, gets an answer, and kills it. What sits on the home screen is an archived view tree that
the system can re-lay-out and re-tint without you. Battery is the reason. A hundred widgets running
code all day would end the device.

Three consequences follow, and everything else in this section is downstream of them:

1. **You cannot push an update.** You can only ask the system to throw away what it has and ask you
   again (`WidgetCenter.shared.reloadAllTimelines()`).
2. **You have no persistent state.** Every wake-up starts from nothing. Anything the widget knows,
   it read from disk during that wake-up.
3. **You have a few seconds.** Not enough for a network request you did not plan for, and nowhere
   near enough to boot a JavaScript engine.

## `TimelineProvider` and `TimelineEntry`

A `TimelineEntry` is one frame of the slideshow: a date, plus whatever data your view needs to
render at that date. Ours is trivial:

```swift
// ios/SimplePhoneWidget/LauncherEntry.swift
struct LauncherEntry: TimelineEntry {
    let date: Date
    let apps: [LauncherApp]
    let theme: Theme
}
```

A `TimelineProvider` is the object the system asks for those frames. It has exactly three methods,
each answering a different question:

| Method          | The system is asking                                            | Must be         |
| --------------- | --------------------------------------------------------------- | --------------- |
| `placeholder`   | "Draw something instantly, right now, I need a shape."           | Synchronous     |
| `getSnapshot`   | "Draw one representative frame for the gallery or a transition." | Fast            |
| `getTimeline`   | "Give me the frames and tell me when to come back."              | Can do real work|

### Why `placeholder` uses defaults and `getSnapshot` reads disk

This asymmetry in `ios/SimplePhoneWidget/LauncherProvider.swift` looks like a bug and is not:

```swift
func placeholder(in context: Context) -> LauncherEntry {
    let config = LauncherConfig.default          // bundled defaults, no disk read
    return LauncherEntry(date: Date(), apps: config.apps, theme: config.theme)
}

func getSnapshot(in context: Context, completion: @escaping (LauncherEntry) -> Void) {
    completion(makeEntry())                      // ConfigStore.load(), reads the App Group
}
```

`placeholder` runs in three situations where reading the user's data is either impossible or wrong:

- **It must be synchronous.** There is no completion handler in the signature. It returns a value
  directly. Anything slow blocks the UI that is trying to draw your widget's outline.
- **It must be non-empty.** The system uses it to size and shape the redacted skeleton shown while
  the widget loads. An empty list produces a collapsed, wrong-looking placeholder.
- **It must not show user data.** The same placeholder is rendered in contexts where the user's
  private content should not appear, and it may be rendered redacted, where real names would leak
  through the shape of the layout.

`getSnapshot` has none of those constraints. It gets a completion handler, so it can take its time,
and it is meant to be representative, so real data is correct there.

**Do not "clean this up" into a single `makeEntry()` used by all three methods.** That is the most
tempting refactor in the file and it is wrong in both directions: `placeholder` would start reading
disk synchronously, and it would show user data where it should not.

## Why `policy: .never` is correct here, and only here

```swift
completion(Timeline(entries: [makeEntry()], policy: .never))
```

One entry, and a reload policy that means "do not come back on your own, ever."

This widget shows a list of app names. Nothing about it changes with time. There is no countdown, no
next-event, no stock price. A time-based refresh policy would burn the system's refresh budget to
re-render identical pixels.

**`.never` is correct only because something else triggers the reload.** `ConfigStore.save()` ends
with:

```swift
WidgetCenter.shared.reloadAllTimelines()
```

and the React Native side calls the same thing through `LauncherNative.reloadWidget()` after every
single write. **Those two halves must be ported together.** Drop the reload call and the widget
freezes at whatever it last rendered, permanently, with no error and no way for the user to force a
refresh short of removing and re-adding the widget.

### The reload budget

`reloadAllTimelines()` is a request, not a command. The system allocates a widget roughly **40 to 70
refreshes per day**, and the exact number depends on how often the user looks at the widget, battery
state, Low Power Mode, and how well-behaved the extension has been. Exceed it and your reload
requests are quietly dropped or deferred, sometimes for hours.

For this app that budget is generous. A user who edits their launcher 40 times in a day is doing
something unusual. But it is a real ceiling, and it is why the Appearance screen's segmented control
commits on **discrete tap** rather than continuous drag: a slider that fired a reload per frame
would exhaust the day's budget in about two seconds, and then the widget would stop reflecting
changes for everyone including the user who was not dragging anything.

## `containerBackground(for: .widget)` is mandatory on iOS 17+

```swift
content.containerBackground(for: .widget) { theme.backgroundColor }
```

Before iOS 17, a widget painted its own background however it liked. Since iOS 17 (and this is
enforced, not advisory), a widget must declare its background through this modifier so the system
can remove or replace it: on the iPad Lock Screen, in StandBy, on the desktop in macOS, and anywhere
else Apple decides a widget should be tinted or de-chromed.

If you drop it, the widget does not fail to build. It renders **letterboxed inside a default system
background**, and the theme's dark/light choice, the entire point of this app's Appearance screen,
disappears. It looks like a layout bug and it is a missing modifier.

## What `contentMarginsDisabled()` actually does

Since iOS 17 the system applies default content margins to every widget, roughly 16 points on each
side, so that third-party widgets line up with Apple's. `contentMarginsDisabled()` turns that off
and gives you the full surface.

This widget disables them, which means the bare `.padding()` inside `WidgetViews.swift` is the
**only** inset in the entire layout. That makes the two modifiers a matched pair:

- Drop `contentMarginsDisabled()` and the padding doubles. Large text gets cramped and the row limits
  (1 / 3 / 6) stop fitting.
- Drop the `.padding()` and text touches the widget edge.

Both are one-line changes and both look like harmless cleanup. They are not.

## The `kind` string must never change

```swift
StaticConfiguration(kind: "SimplePhoneLauncher", provider: LauncherProvider()) { ... }
```

`kind` is the widget's identity as far as the system is concerned. When a user drags your widget
onto their home screen, iOS persists that string in its own database and uses it forever after to
ask *which* widget it should be rendering.

Rename it and every already-placed widget on every device goes blank or unconfigured. The user has
to notice, delete it, and add it back. There is no migration API and no way to alias an old kind to
a new one.

`"SimplePhoneLauncher"` is inherited from the original Swift app, so widgets placed from that app
keep working after installing this port. It is a permanent string. Treat it like a database column
name in production.

## Row limits and the family switch

```swift
switch family {
case .systemSmall:  smallView            // apps.first only
case .systemLarge:  listView(limit: 6)
default:            listView(limit: 3)   // systemMedium, and anything else
}
```

The limits 1 / 3 / 6 are hard-coded and do **not** react to the theme's text size. At `extraLarge`
(44pt widget font), six rows on `systemLarge` only fit because `LauncherRowLabel` applies
`minimumScaleFactor(0.5)` and lets long names shrink rather than truncate. Any change to the VStack
spacing (16), the padding, the font sizes, or `fontWeight(.semibold)` shifts what actually fits.
Re-check `systemLarge` at `extraLarge` with long app names after touching any of them.

Also note that `default:` serves `systemMedium`. If you add `.accessoryRectangular` or
`.systemExtraLarge` to `supportedFamilies` without extending the switch, those families silently
render the 3-row layout at widget font sizes, which overflows badly on a Lock Screen accessory.

## No `NSExtensionPrincipalClass`

`ios/SimplePhoneWidget/Info.plist` declares only:

```xml
<key>NSExtension</key>
<dict>
  <key>NSExtensionPointIdentifier</key>
  <string>com.apple.widgetkit-extension</string>
</dict>
```

That is correct and complete for a SwiftUI extension whose entry point is `@main struct
SimplePhoneWidgetBundle: WidgetBundle`. The `@main` attribute generates the entry point at compile
time.

Older Objective-C widget templates declare `NSExtensionPrincipalClass`, and copying that habit into
a SwiftUI widget breaks the extension at launch, because the system then tries to instantiate a
class that does not exist. Same for a storyboard key. Do not add either.

---

# Part 2: Expo Modules

## What a local Expo module actually is

`modules/launcher-native/` is a **local Expo module**: a small native library that lives in your
project rather than in `node_modules`, and that Expo's autolinking picks up automatically.

It is not a config plugin (those modify the Xcode project at prebuild time, which this project never runs, and run no
device code). It is not the old React Native bridge module either, with its `RCT_EXPORT_METHOD`
macros and its NSDictionary marshalling. It is a Swift class that declares its JS-facing API in a
DSL:

```swift
public class LauncherNativeModule: Module {
  public func definition() -> ModuleDefinition {
    Name("LauncherNative")

    Constants(["appGroupId": "group.br.dev.unio.tsp"])

    Function("readConfigJSON") { () -> String? in ... }
  }
}
```

`definition()` is not executed like normal imperative code. It builds a description of the module
that Expo's runtime reads to wire up the JS side. Argument types are inferred from the Swift closure
signature and validated at the boundary, which is why there is no manual type-checking or unwrapping
in the module body.

### The three files, and what each one is for

```
modules/launcher-native/
  expo-module.config.json         tells autolinking this module exists
  index.ts                        the typed TypeScript facade
  ios/
    LauncherNative.podspec        tells CocoaPods how to compile the Swift
    LauncherNativeModule.swift    the actual code
```

**`expo-module.config.json`** is the entry point for the whole mechanism:

```json
{ "platforms": ["apple"], "apple": { "modules": ["LauncherNativeModule"] } }
```

During `pod install`, `expo-modules-autolinking` scans `node_modules` **and the local `modules/` directory**
for this file. Every module it finds gets added to the generated Podfile and registered with the
runtime. The `modules` array names the Swift **class**, and the name must match exactly, because
that is the string the generated registration code uses.

**The podspec** is ordinary CocoaPods: name, platform floor (`ios, '17.0'`, matching the widget),
`dependency 'ExpoModulesCore'`, and `source_files`. Nothing Expo-specific. It exists because the
generated Podfile needs a pod to point at.

**`index.ts`** is the only file the rest of the app imports:

```ts
import { requireNativeModule } from 'expo';
const LauncherNative = requireNativeModule<LauncherNativeModule>('LauncherNative');
```

`requireNativeModule` looks the module up **by the string passed to `Name(...)` in Swift**, not by
the class name and not by the folder name. It returns the installed host object, and it throws
immediately if the module is missing rather than handing back `undefined` for you to trip over
later. Three different names are in play (folder, class, `Name(...)`) and only the last one is the
lookup key.

Wrapping it in a typed interface in `index.ts` is the only place TypeScript gets to know these
functions exist. The native side cannot generate types for you.

## `Function` vs `AsyncFunction`, and why it matters here

This is the single most important thing to understand about the Expo Modules API, and it is one word
of difference in the source.

**`AsyncFunction`** returns a `Promise` in JavaScript. The work is dispatched to a module queue, off
the JS thread, and the result is delivered back later. This is the safe default and the right choice
for anything that can be slow: network, file I/O, image processing, database work.

**`Function`** is **synchronous over JSI**. There is no Promise, no queue hop, no serialization
round trip. JSI (JavaScript Interface) lets native code install real C++-backed host objects
directly into the JS runtime's global scope, so calling one is a direct function call into native
code on the JS thread, the way `Math.max` is:

```ts
const json = LauncherNative.readConfigJSON();  // a string, right now, not a Promise
```

The old React Native bridge could not do this at all. Every call was asynchronous message-passing
over a serialized queue. JSI is what removed that constraint, and it is the core of the New
Architecture (mandatory since SDK 55, so it is simply how things work now).

### Why the local functions here are synchronous

`readConfigJSON`, `writeConfigJSON`, `reloadWidget`, `resolvedFontFamily` and the rest of the local
reads are all declared with `Function`. That is deliberate, and it buys one specific thing.

The original Swift app's `LauncherStore.init` called `ConfigStore.load()` synchronously. By the time
the first view rendered, the config existed. There was no loading state, because there was no moment
at which the config was unknown.

Synchronous `Function` reproduces that exactly:

```ts
const [config] = useState(() => loadConfig());   // lazy initializer, runs during first render
```

No `useEffect`, no `loading` boolean, no splash screen held open, no flash of an empty list before
the apps appear. The store is correct on the first frame.

The cost is that these calls block the JS thread. That is acceptable **only** because of what they
do: a `UserDefaults` read of a few kilobytes, backed by an in-memory cache that iOS has usually
already faulted in. Sub-millisecond. If any of these ever grew to touch the network, decode an
image, or scan a directory, it would need to become an `AsyncFunction`, and the store would need a
loading state, and this whole paragraph would stop being true.

That is exactly what happened to the four weather functions, and why they are the module's only
`AsyncFunction`s: `fetchForecastJSON`, `weatherAttributionJSON`, `searchPlacesJSON` and
`resolvePlaceJSON` all wait on Apple's servers. They take Swift `async` closures, which Expo runs off
the JS thread and resolves as Promises. Nothing in the store waits on them: the screen that uses
them has its own loading state, and the config still loads synchronously on the first frame.

**Rule of thumb:** `Function` for cheap, bounded, local work where synchronicity buys you a simpler
architecture. `AsyncFunction` for everything else. When in doubt, `AsyncFunction`.

## Why this module exists at all

`@bacons/apple-targets` ships an `ExtensionStorage` module that almost does this job (it was
evaluated while this project was still on CNG). Three reasons
we do not use it, all of them worth understanding:

1. **`setObject` round-trips through `JSONSerialization`,** which can coerce a JS boolean to `1`.
   The full failure chain is in the README, and it ends with the user's entire app list silently
   reset to defaults. This project passes a `String` across the boundary so that JavaScript owns the
   exact bytes and nothing in the middle gets an opinion about them.
2. **It cannot read the legacy `Data` value** the old Swift app wrote under `launcher_config`, which
   is what makes the in-place upgrade work.
3. **It has no font resolver.** React Native cannot express SwiftUI's `Font.Design`, so
   `resolvedFontFamily` uses `UIFontDescriptor.withDesign(.rounded / .serif / .monospaced)`, the
   public API that turns a design into a concrete family name RN can put in a `fontFamily` style.
   Without it, the in-app widget preview renders in different typefaces than the real widget, which
   defeats the point of having a preview.

## App Groups from the native side

An App Group is a **shared container**: a `UserDefaults` suite plus a shared filesystem directory
that multiple binaries signed by the same team can both open, provided each one carries the
`com.apple.security.application-groups` entitlement naming that group.

```swift
let defaults = UserDefaults(suiteName: "group.br.dev.unio.tsp") ?? .standard
```

Four things about that line are worth internalizing:

**The initializer returns an optional, and `nil` is not an error you can inspect.** It fails when the
suite name is malformed, or the process is not entitled to that group. You get `nil`. No `Error`, no
`errno`, no log. That is why the fallback exists and why the failure is undetectable from inside the
process, as described in the README.

**Entitlements are a signing-time fact, not a runtime one.** The entitlement is baked into the
signature by the provisioning profile. You cannot check for it, request it, or repair it at runtime.
If the build was signed without it, the running binary simply cannot see the container, forever.
This is the shape of most iOS capability failures: things degrade to silence rather than erroring,
because the entitlement is verified before your code ever runs.

**The id belongs to a team.** App Group ids are globally unique, and whoever registers one owns it.
Moving this project from a free personal team to the paid Unio team meant a new group: Apple will
not issue `group.com.guilherme44.simple-phone` to a second team, and a process signed by one team
cannot open another team's container. Changing team is changing container, and the data does not
follow on its own. Renaming the group inside one team is the same: the final `group.br.dev.unio.tsp`
started as an empty container next to the development `group.com.guilherme44.tsp`, and the data
crossed as one copied plist (README, "Moving a phone to a new group").

**The string is written five times, and that is the cheaper option.** Both entitlements, plus a
literal in `ConfigStore.swift`, `QuoteCatalog.swift` and `LauncherNativeModule.swift`. One shared
constant was considered and rejected: the widget is a separate binary, the module is a pod that
cannot see the app target, and `QuoteCatalog` may import only Foundation. The most that could be
shared is the widget's `AppGroup` compiled into the app target too, which costs a cross-target file
reference in `project.pbxproj` and still leaves the module's copy. A drift between the literals
builds, signs and runs, so `src/store/__tests__/appGroup.test.ts` reads all five and compares them.

Also worth knowing: `UserDefaults` is not a database. It is a plist that gets loaded into memory
whole and written back whole, and it is intended for small values. One JSON config of a few
kilobytes is exactly the intended use. A list of thousands of apps with per-app images would not be,
and would want the shared *directory* half of the App Group instead.

---

# Part 3: Bare vs CNG, in 2026

The terminology here is old and half of what you will find online is stale. Here is the current
state.

**"Bare workflow"** used to mean: you have `ios/` and `android/` directories committed to your repo,
you open Xcode, you edit things there, and you own them from then on. The opposite was the "managed
workflow", where you never saw native code at all and were limited to whatever Expo Go supported.

**That dichotomy is gone.** It has not been how Expo works for several SDK cycles. What replaced it
is **CNG: Continuous Native Generation.**

CNG means the native projects are **build artifacts derived from a declarative spec**, exactly the
way `node_modules` is derived from `package.json`:

```
app.json  +  config plugins  +  targets/  +  modules/
                       |
              npx expo prebuild
                       |
                       v
                  ios/  (disposable)
```

The real question is not "managed or bare". It is whether `ios/` is **input** or **output**.

**This project treats `ios/` as input.** It is committed source, hand-edited in Xcode, and
`npx expo prebuild` is forbidden here because it would regenerate and destroy it.

That is a deliberate reversal of the Expo default, made for two reasons:

1. **Learning.** Under CNG the Xcode project is a black box a plugin rebuilds. You learn the
   plugin's config schema, not Xcode. Owning `ios/` means you can open the project, see both
   targets, see the embed phase that puts `SimplePhoneWidget.appex` inside `SimplePhone.app`, and
   change any of it directly.
2. **Fewer moving parts.** Getting a hand-written Swift extension into a CNG project requires
   `@bacons/apple-targets`, a single-maintainer package whose pbxproj writer is still an alpha. This
   project used it once to generate the target, then removed it. What it produced is now ordinary
   committed project state that nothing regenerates.

### What you give up

Be honest about the trade, because it is real:

| Under CNG                                  | Under bare (here)                             |
| ------------------------------------------ | --------------------------------------------- |
| `app.json` drives icon, splash, plist       | Xcode drives them; `app.json` is inert for those |
| SDK upgrade: regenerate and move on         | SDK upgrade: hand-merge native changes        |
| `.pbxproj` never conflicts in git           | `.pbxproj` can and will conflict              |
| Adding a plugin "just works"                | A plugin that patches native code does nothing |

That last row is the one that bites. A config plugin only runs during prebuild. **Installing an npm
package whose install instructions say "add this plugin to app.json" will not work here** — you have
to read what the plugin does to the native project and apply it in Xcode yourself.

### Where custom native code goes here

| What you need                         | Where it goes                | Mechanism                     |
| ------------------------------------- | ---------------------------- | ----------------------------- |
| A native module callable from JS      | `modules/<name>/`            | local Expo module, autolinked |
| An app extension (widget, share, ...) | `ios/<TargetName>/`          | a target you add in Xcode     |
| Xcode project or plist changes        | `ios/`                       | Xcode                         |

Local Expo modules still work exactly as before: `expo-modules-autolinking` scans `modules/` during
`pod install`, so `modules/launcher-native/` is picked up with no prebuild involved. That is why the
bridge survived the conversion untouched.

### One caveat worth knowing

Some settings live in files that prebuild used to own. For example, the SDK 57 escape hatch for the
Hermes V1 memory regression (Hermes V1 plus `react-native-reanimated` raises memory usage 25 to 30
percent even when Reanimated is idle) is:

```json
// ios/Podfile.properties.json
{ "expo.useHermesV1": "false" }
```

Under CNG that edit would be erased by the next prebuild and would need a config plugin to persist.
Here it is simply a committed file you edit and keep. This is the upside of bare: the escape hatch
is a one-line change instead of a plugin.

---

# Part 4: The relay cover

A widget row cannot open a third party app. The tap lands here, a full-screen
cover carries a phrase, and the app forwards you on. Everything below is what
that round trip actually costs on a device, and none of it is visible in a
simulator, which refuses third-party schemes.

Read `RelayGate.swift`, `RelayReturn.swift` and `RelayRoute.swift` alongside
this. They hold the rules; this holds the reasons.

## The scene lifecycle

**An app built with the iOS 27 SDK that has not adopted the UIScene lifecycle
does not launch.** UIKit traps (`EXC_BREAKPOINT`) in
`_UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption` while the first
scene is being created, before any code in this repo runs. Apple warned at
WWDC25 that this would come with the next major SDK; it arrived here as the first
Xcode 27 build crashing on every launch while the widget kept working. The fix
is `UIApplicationSceneManifest` in `Info.plist` plus `SceneDelegate.swift`.

Adopting it moves things, and the relay depends on every one of them:

| App delegate lifecycle | Scene lifecycle |
| --- | --- |
| cold launch URL in `launchOptions` | `connectionOptions.urlContexts` in `scene(_:willConnectTo:options:)` |
| warm URL in `application(_:open:options:)` | `scene(_:openURLContexts:)` |
| `didBecomeActiveNotification` | `sceneDidBecomeActive(_:)`, and `UIScene.didActivateNotification` for the countdown |
| `didEnterBackgroundNotification` | `sceneDidEnterBackground(_:)`, which the snapshot is documented against |
| `UIWindow(frame:)` in the app delegate | `UIWindow(windowScene:)` in the scene delegate |

UIKit stops calling the app delegate's URL and lifecycle methods altogether,
even when they are implemented, so nothing fails loudly if one is left behind:
it just never runs. A window made with `UIWindow(frame:)` is never put on
screen, which for the cover would mean the app list during the handoff.

**The launch URL arrives once now.** Under the app delegate, UIKit also called
`application(_:open:options:)` after launch, which is how expo-linking learned
the initial URL Expo Router reads. `scene(_:openURLContexts:)` is not called for
it, so `SceneDelegate` replays both halves itself: the URL goes into React
Native's `launchOptions`, and anything that is not a relay is passed to
`AppDelegate.forwardToLinking`, the path the Expo subscribers and RN's Linking
were written for.

**A warm URL can arrive twice.** On iOS 26 and later `scene(_:openURLContexts:)`
is reported to fire twice for one tap, home screen widgets in particular (Apple
forums thread 801287, FB20301454). `RelayDelivery` folds the repeat: the same URL
within a second of the accepted one is the same tap. Being mid-relay is not
enough on its own, because a widget in the Today View can be tapped over the
running app without it leaving, and the same row tapped again over a pinned
cover means "go now".

Why a hand-written scene delegate rather than Expo's `EXExpoAppSceneDelegate`:
that one needs `expo` 57.0.23 or newer, its config plugin only runs under
prebuild, and it starts React Native inside `scene(_:willConnectTo:options:)`
before the app sees the URL. The relay needs the opposite order, the cover up
before React Native starts and a relay URL never forwarded to JavaScript. RN
0.86's factory takes any window (`startReactNative(withModuleName:in:)`), which
is all this needs.

## Who the relay answers

A URL scheme has no caller identity. `sourceApplication` is nil for every app
outside the team, and a widget tap carries none either, so the relay cannot
ask who sent it. It can ask what the sender wants opened, and the widget can
only ever have linked two kinds of thing: a row the user saved, or one of its
own fallback rows. `RelayAllowance` honours exactly those, as exact strings,
and nothing that names this app's own scheme.

Exact strings, not parsed URLs, because the payload of a real tap IS the
stored string: `DeepLink.launchURL` escapes every reserved character and
`URLComponents` decodes once. Parsing first would add a normalisation step
the two sides do not share. A prefix or scheme match would let a configured
`spotify://` vouch for any Spotify deep link a page cares to send.

A refusal is deliberately quiet. The URL is handed on as if it were not a
relay, Expo Router sends it to `/open`, and that screen only goes back.

**Known behavior: a stale row is refused too.** The list is read at tap time,
and a reload is a request rather than a redraw, so for a few seconds after a
row is edited or deleted the widget can still draw the old one. A tap on it
opens TSP instead of the old target, which from the home screen looks like the
widget doing nothing. Accepted: it is rare, it needs the app in the foreground
a moment earlier, and for a deleted row it is the right answer. If it ever
shows up in practice, the cheap fix is a grace set holding the previous save's
`urlString`s. Loosening the comparison to a prefix or a scheme is not a fix.

The whole decision is `RelayRoute.decide`, and `Relay.handle` only acts on it.
That is what lets `./scripts/test-relay-gate` build links with the widget's own
`DeepLink.launchURL` and run the app's real decision on them.

## The dead 420 milliseconds

**iOS delivers no touch to this app for roughly the first 420ms of a widget
tap.** Measured, not guessed. A trace of eleven real taps on an iPhone 17 Pro
running iOS 26.6:

| Moment | When |
| --- | --- |
| `application(_:open:)` runs | 0 |
| `didBecomeActive` | 0.21 to 0.23 |
| earliest touch the app ever saw | 0.42 |

Never once earlier, and not on the host window either, which listens precisely
to catch that case. For that first stretch the finger belongs to the home
screen and the system does not hand it over.

That trace predates the scene lifecycle. `scene(_:openURLContexts:)` and the
scene's activation are the same two moments under new names, but nobody has
re-measured them, so `touchSettleDelay` is still the iOS 26.6 number.

Two consequences shaped the whole feature.

**A duration counted from the relay is partly spent on a picture.** The phrase
is visible from 0 because iOS is replaying the snapshot taken at the last
backgrounding, so a "1.5 second" cover used to offer 1.36 seconds you could
touch and 0.4 you could only look at. The countdown now starts after
`touchSettleDelay`, so the number in the Phrases screen means what it says.

**A press on reflex cannot work, and no API can see it.** So the app answers the
press it did get, immediately and in two ways: a light haptic and the badge
freezing. A press that does not buzz is a press that never arrived. Lift, press
again. That is the fact rather than a description of it, which is worth more
than any hint text.

## A countdown that cannot lie

The badge at the top of the cover shows how long the phrase has left, and its
countdown **starts when the app can be touched, not when the relay began.**

Starting it at zero was the obvious thing and it is not possible. For that first
stretch the app is not drawing at all: the screen is a still snapshot the system
took before the app left, and a still frame cannot count. Anything animated
there is frozen at whatever value it was painted with and then jumps.

So the start line moves instead. The timer already started at
`didBecomeActive + touchSettleDelay` for the reason above, and the ring now
starts there too. The two agree, nothing jumps, and the price is that the phrase
is on screen for a few hundred milliseconds longer than the ring claims. Nobody
notices 300ms on a phrase. Everybody notices a counter that jumps.

The alignment then pays for itself twice, because it makes the dead window
legible without a word of explanation: **a ring that is moving is a cover that
can be caught.** Before it moves, nothing is reachable and nothing is counting,
so there is nothing on screen making a promise the platform will not keep.

Both boundaries sweep **clockwise**, and draining is the natural place to get
that wrong. Animating `strokeEnd` down from whole retracts the arc's leading edge
anticlockwise, which against a pin that fills clockwise reads as two unrelated
animations arguing with each other. `strokeStart` up from nothing eats the ring
away from the same end the pin grows from, so the second gesture looks like it
continues the first.

## Hold to read, drag to keep

The pin is driven by DISTANCE, not by time. Resting a finger pauses the cover,
for as long as you like, and commits to nothing. Dragging closes the pin ring in
proportion to how far the finger has travelled; coming back toward where it
started opens it again; whole means pinned.

**Held and pinned are not the same suspension.** A cover that was pinned already
carries the pin's controls and the drag that leaves it, and comes back needing
only its gate locked again. One that was merely HELD carries none of that, and
locking it produced a full-screen phrase with no countdown, no controls and no
working gesture, surviving a relaunch — the worst failure this code can have,
reintroduced through the newest path into it. A held cover therefore comes back
through the same code that builds a pin from scratch.

The pin's controls are tagged so they can be taken off as a group, and
`clearCoverGestures` does exactly that. A pinned cover walked away from is left
standing on purpose, and the next warm relay reuses whatever cover it finds:
without stripping them the launch inherited that pin's Copy, Share and "Open The
Simple Phone", and the last of those silently cancels the relay the user just
asked for.

It was a 1.2 second hold first, and the reason it changed is the dead window
above. A timed hold asks the user to commit before they know whether they were
heard: a press that never arrived cost them the entire wait before anything told
them so. A drag answers in the first millimetre, because the ring is following
the thumb rather than a clock.

It also separates two intentions that a timeout had to guess between. Wanting to
finish reading and wanting to keep the line are different things, and neither is
now a timeout on the other.

The travel is measured from where the finger was first **seen**, not from where
it landed — on a warm relay those are not the same point, since the first
stretch of the touch belonged to the home screen. Seen is the honest baseline
and it is the one the user's eye agrees with, because the ring starts moving
from that same instant.

### The whole of the gesture

A finger down on the cover can end in exactly four ways, and only one of them
needs anything more than lifting.

| What the finger does | Glyph | Ring | On lifting |
| --- | --- | --- | --- |
| Rests, or moves under 8pt | pause | at nothing | the countdown resumes where it stopped |
| Drags **down** under 120pt | pause | part closed | the countdown resumes where it stopped |
| Drags **down** past 120pt | pause | closed, one buzz | the cover is pinned |
| Drags **sideways** under 60pt | forward | part closed | the countdown resumes where it stopped |
| Drags **sideways** past 60pt | forward | closed, one buzz | goes to the app |
| Is cancelled by the system | — | — | the countdown resumes, WHATEVER the ring said |

That last row is a decision, not a fallthrough. A call arriving or a system
gesture claiming the touch is not the user deciding, so a closed ring is thrown
away rather than honoured: acting on it pinned the cover, or launched the app,
on an interruption they had no part in.

**Nothing acts while the finger is down.** Closing a ring is a promise about
what lifting will do and nothing more, which is what makes both gestures
retractable: drag back, the ring opens, the buzz is taken back, the finger is
free again.

Pinning used to fire the moment its ring completed, on the reasoning that the
finger stops mattering once the cover is staying. It read as the gesture going
off in the user's hand — the cover pinned itself and its controls appeared under
a thumb that was still moving, with no way back short of the exits. The two
gestures also stopped rhyming, and one of them having a different relationship
with the finger than the other is the kind of thing a hand notices before a head
can name it.

**One gesture at a time**, decided by whichever axis has travelled further, and
the ring and the glyph always agree because the same answer picks both. Switching
axes mid-drag hands both over: a sideways drag that turns downward becomes a pin
in progress, and the arrow becomes a pause again.

Letting the two run side by side is what put a forward arrow on a cover that had
just been pinned. The ring answered the drag down while the glyph still answered
the drag sideways, and neither was wrong on its own — which is the tell that the
model was missing, not the drawing.

**8 points of slack** before either axis owns anything. Below that a resting
thumb's own tremor decides which is larger, and the glyph flickers between pause
and forward on a hand that is holding still.

**Sixty points against a hundred and twenty**, because they ask for different
things. Skipping ahead only brings forward what the cover was going to do on its
own; pinning takes the launch away entirely and should cost more than a flinch.

### Leaving a cover that is already pinned

The same gesture, the same glyph, the same ring, the same sixty points. **The way
out has the shape of the way in**, which is the only reason anyone would guess it
exists. The rings were retired when the cover pinned, so the drag brings them
back, and a drag that stops short puts the pinned look straight back.

There used to be a tap here as well and it is gone. It was the one way out of
this cover that cost nothing, on a cover that exists *because* the user
deliberately stopped the screen from moving, so a stray thumb undid the very
thing they had asked for. It was also the only gesture on the whole cover that
acted with no ring behind it. The button at the bottom is still there for
anyone who would rather aim at a target than drag.

The return card's way back to the app you came from is the same gesture again,
and it uses the same `CoverDrag(canPin: false)`. Its badge starts invisible:
nothing there is counting and nothing is paused, so the ring appears only once a
finger begins moving toward the way out, and there is no pause glyph at all — a
pause on that screen would be describing a state that does not exist. It is only
added when there IS somewhere to go back to, because a badge answering a drag
that leads nowhere is an offer the card cannot keep.

Three screens, one gesture: skip ahead from a cover that is counting, leave one
that is pinned, go back from the card. Same arrow, same sixty points, same ring.

The exit's armed flag is its own rather than the hold's, because
`CoverView.touchesEnded` calls `forgetHold` on a pinned cover too and UIKit gives
no order between that callback and a recogniser's `.ended`. Sharing one flag made
the exit work or not depending on which arrived first.

### Down only, and what makes that survivable

Coming back up unwinds the pin ring rather than closing it from the other side,
which is what makes backing out feel like backing out.

That leaves the bottom 120pt of the screen unable to reach the threshold, because
the glass runs out before the distance does, and that band is exactly where a
thumb rests when the phone is held in one hand.

It is survivable only because **lifting no longer hands off**. A thumb that
landed too low presses again higher up and loses nothing: the countdown simply
carries on. Under the earlier rule, where a press marked the relay due, the same
finger cost the user their launch — one attempt per relay, its success decided by
where the thumb happened to land, with the ring answering the drag, stalling part
closed, and reading as a broken app. The fix at the time was to accept an upward
drag as well. Making a press mean nothing on its own replaced it.

The travel belongs to **one** finger, named by its `UITouch`. `UIEvent` delivers
touches in an unordered `Set`, so without an identity a second finger resting on
the glass has its position measured against the first finger's origin: the
distance between two thumbs, read as a drag nobody made, pinning the cover with
no travel at all. For the same reason a lift is only a lift when it is the last
one — letting go of the passenger used to wipe the origin and unwind the ring
under a thumb that had not moved.

A **pause** sits at the centre once a finger is down, and stays after the pin.
Not a padlock: a padlock says you cannot leave, which is false, since a drag
sideways and the button both still work. A pause says nothing happens until
you say so, which is what is actually true, and it is the same word the frozen
ring is already saying.

A padlock glyph inside a ring failed twice before this, both times drawn into a
bare `CALayer` positioned under the finger. The pause renders because the badge
is an ordinary `UIView` at a fixed place in the hierarchy, with the glyph in a
`UIImageView` (see "SF Symbols in a UIImageView" below for the other half of
why).

## Touches on the cover

The cover is its own `UIWindow` above everything, and touches reach it three
different ways depending on when the finger lands.

**`CoverView.touchesBegan`** is the ordinary case.

**`CoverView.touchesMoved`** is the finger that landed during the app-switch
animation. It produces no `touchesBegan` here, having begun while the home
screen still owned it, and surfaces only once it moves.

**`CoverWindow.sendEvent`** is the same finger when it does not move at all.
`UIEvent.allTouches` carries touches in the `.stationary` phase, which produce
no view callbacks whatsoever. Without this the stationary-finger case could hold
the cover but never freeze the badge, so it could never pin anything.

There is a fourth listener, on the app's **own** window rather than the cover's:
a zero-duration `UILongPressGestureRecognizer` for the stretch where the overlay
is being drawn but is not necessarily the window UIKit routes the touch to.

### Every route must say both halves

All four speak to two pieces of state, the gate and the badge, and **a route
that tells one and not the other is a bug every time.** Two of them shipped that
way and both were caught in review rather than on the device.

`sendEvent` called `fingerLanded` on the way down and only `gate.release` on the
way up, and the host-window recogniser spoke to the gate alone. The failures do
not look alike, which is the point: the first strands a hold flag set forever,
so the badge and the pin quietly stop working for the life of the process; the
second lets the ring drain past zero while the handoff is held back, a cover
sitting still with nothing on screen admitting why.

The state has no owner that can enforce this, so the rule has to be read. If you
add a touch route, it says both halves or it says nothing.

### Recognisers cancel touches, and the window outlives the relay

The cover's window is only torn down when the user comes back with nothing
pending, so it survives many relays. Every pin and every return card used to
add another gesture recogniser to the same view, and a `UIPanGestureRecognizer`
among them **cancels the touches the view is using** as soon as it starts
recognising. A thumb's natural drift was enough: the ring vanished and the
target opened.

Holding therefore degraded the more the feature was used, which is the shape of
a leak rather than a bug in the hold. Two fixes, and either alone hides the
other:

- `clearCoverGestures()` when a relay begins.
- `cancelsTouchesInView = false` on every recogniser added here.

## One paint, two audiences

The hardest problem in this file, and the one worth understanding before
changing anything about rolling.

The cover painted on the way out has to serve **two** later moments:

1. **A return.** The user taps the `TSP` breadcrumb, and the card shows the line
   they missed. iOS replays the exit's snapshot during the whole animation.
2. **The next launch.** A warm relay keeps whatever is painted rather than
   re-drawing, which is what stops the text swapping mid-transition.

These want opposite things, and both naive answers are wrong:

- **Roll on the way out** and the snapshot carries a line the card then
  corrects. The user watches the phrase change under them on the way back.
- **Do not roll** and the line never changes. Worse, and older: the pending
  return that would gate the skip is only consumed by opening the app, and
  somebody who only ever taps the widget never opens it.

The question is neither. It is **"was the last card ever collected?"** A card
still owed when a new relay starts means the user went back to the home screen
and launched something else instead of tapping the breadcrumb: that line is one
they chose not to read, and the next exit is free to roll.

So an exit ending a relay someone may still return to keeps its line, and the
exit after one they walked away from rolls. A line repeats at most once, and
only to the person who ignored it.

**A cold relay counts as uncollected.** `pendingReturn` is memory-only, so a
process killed between relays takes the evidence with it. Without treating cold
as proof, the exit always found a fresh pending return, always kept the line,
and the next cold relay restored the very same one: the phrase froze for good.
Cold is the *ordinary* case for a launcher, since iOS reclaims it while you are
in the app it launched.

### Rolling and counting are not the same act

They used to be one call, which is why every arrangement above broke something:
keeping a phrase for the card meant not counting it.

- `roll` picks and paints. It runs on a backgrounding, and what it paints may be
  replaced by a card or never foregrounded at all.
- `countAsShown` scores, on the relay that actually puts the line in front of
  somebody.

This also retires an inaccuracy the code used to admit to: the app-switcher card
and a plain icon launch raise the cover without anyone launching anything, and
used to score for it.

## SF Symbols in a UIImageView

`UIImageView` honours `tintColor` **only for a template image**, and
`UIImage(systemName:)` returns `.automatic`, which a plain image view renders in
the symbol's own colour: black. A black padlock on a black cover is invisible,
and the pin looked broken when the only thing missing was its colour.

`UIButton` resolves this itself, which is why Copy and Share appeared and the
padlock did not. Colour it into the image instead:

```swift
UIImage(systemName: "lock.fill", withConfiguration: config)?
  .withTintColor(colour, renderingMode: .alwaysOriginal)
```

## The worst failure this code can have

A launcher that never launches. It is worth naming because two separate bugs
have reached it, and both looked harmless in isolation.

A pinned cover the user walks away from used to leave the pin set: `endRelay`
only drops `relayInFlight`, and `dismiss` refuses to run while a relay is in
flight, so nothing unlocked. The next tap then armed behind a pin with no ring,
no controls and no gestures left on screen. Neither the pin nor
`clearCoverGestures` was wrong alone; together they closed the last door.

`arm()` therefore clears the pin and the finger with it. `isHeld` is otherwise
preserved across arming, because a press can legitimately land before the relay
is armed, but a press still down when the cover was pinned belongs to that
cover: nobody holds a phone through someone else's launch.

## Testing the native half

The app target has no XCTest bundle, and adding one means surgery on a committed
`pbxproj`. So `scripts/test-relay-gate` compiles the real files against
`scripts/relay-gate-tests.swift` and runs the cases:

```bash
./scripts/test-relay-gate
```

`npm test` does **not** run it. This works only while `RelayGate.swift`,
`RelayReturn.swift`, `RelayRoute.swift` and the widget's `DeepLink.swift` and
`LauncherApp.swift` import nothing but Foundation; a single `import UIKit` in
any of them deletes the native half's only executable test, silently.

Two habits the suite depends on:

- **Time is an argument**, never a wait. `durationElapsed(_:)` and
  `consume(at:)` are called by hand.
- **Prove each case bites.** Run it against the wrong implementation and watch
  it go red. A guard written in two places once left every case green while
  nothing enforced the rule, because each masked the other.

`./scripts/test-weather` is the second suite, built the same way, for the weather widget's pure
files. See part 5.

---

# Part 5: WeatherKit and Apple Maps

The weather feature talks to two Apple services and nothing else: WeatherKit for the forecast, and
Apple Maps for city search. Both go through Apple's frameworks, which is why there is no API key in
this repo, no host in `Info.plist` and no request from JavaScript.

## Two processes, one entitlement each

The widget fetches its strip in its own process, in `WeatherFetcher.swift`, inside `getTimeline`.
The app fetches only the preview on the Weather screen, through the module's `WeatherForecast.swift`.
They cannot share that code: the widget is a separate binary and the module is a pod the widget does
not link, so each has its own fetch, its own ten-second deadline and its own copy of the small
`firstOf` helper.

Each binary must be signed with `com.apple.developer.weatherkit`, and that is the easy half.
WeatherKit also checks that the App ID has the **WeatherKit app service** enabled, which is a
separate switch in Certificates, Identifiers & Profiles (App Services tab), apart from the WeatherKit
*capability* that automatic signing sets from the entitlement. A build without the service signs,
installs and runs, and every call fails with an authentication error in the device log
(`WDSJWTAuthenticatorServiceListener.Errors Code=2`). Apple's developer support names it as the most
common WeatherKit failure. It is per App ID, so the widget's `br.dev.unio.tsp.widget` needs it as
well as the app's.

This is not hypothetical. The first device run of this code, on 2026-12-02, signed with both
entitlements and profiles that carried them, logged:

```
[AuthService] Failed to generate jwt token for: com.apple.weatherkit.authservice with error:
Error Domain=WeatherDaemon.WDSJWTAuthenticatorServiceListener.Errors Code=2
"WeatherKit could not generate an authentication token for com.guilherme44.tsp."
NSLocalizedFailureReason=The Apple Weather service returned HTTP 401 for the token request.
NSLocalizedRecoverySuggestion=The most common cause is that the WeatherKit App Service is not
enabled for this app's App ID. WeatherKit has to be enabled in both the "App Services" tab and the
"App Capabilities" tab of the App ID in Certificates, Identifiers & Profiles.
```

It said the same, word for word, for `br.dev.unio.tsp` on the first launch under the final ids,
because a new App ID starts without the service even when the old one had it.

The same signing-tier lesson as the App Group (part 2): the entitlement is decided before the code
runs, and the failure is silence, not a crash. The widget falls back to its cache, which is correct
behaviour and also makes the problem invisible from the home screen.

### Reading the device log without root

`log collect` from an attached iPhone needs root. Launching the app attached to the console with
os_log mirrored to it does not:

```bash
xcrun devicectl device process launch --device <udid> --terminate-existing --console \
  --environment-variables '{"OS_ACTIVITY_DT_MODE":"YES"}' \
  --payload-url 'simplephonern://weather' br.dev.unio.tsp
```

The Weather screen's preview then fetches, and both fetchers log one line either way:
`[weather] WeatherKit forecast: <n> days` on success, `[weather] WeatherKit forecast failed: ...`
with WeatherKit's own error on failure, never the place. The widget's process cannot be attached
like this; its proof is `weather_cache` in the App Group, copied off the phone with
`xcrun devicectl device copy from --domain-type appGroupDataContainer`.

## What the widget draws when it cannot draw a forecast

Three labels, from `WeatherSettings.absence`: weather switched off, no city yet, and a chosen city
with nothing to draw for it. And one rule for the cache, `WeatherSettings.drawable`: only a forecast
for the chosen place is drawn. The strip prints no city name, so the forecast of the city the user
just left, drawn under the new one, would be read as the new one's week for as long as the fetch
kept failing. `getSnapshot` follows the same rule, so a transition never shows what the timeline
would not. The gallery's invented sample is drawn without Apple's mark: it is not Apple's data.

## A deadline that is really a deadline

A widget that hangs is worse than one showing an old forecast: while the provider is blocked, the
system keeps the archived snapshot on screen with no way to say how old it is. So the fetch races a
ten-second sleep.

The obvious tool, a task group with `cancelAll()`, does not work for this. A task group waits for
every child to finish before it returns, cancelled or not, so a WeatherKit call that ignores
cancellation would hold the "timed out" answer for as long as it hangs. `firstOf`, in
`Deadline.swift`, instead resumes a continuation from whichever of two unstructured tasks finishes
first, guarded by a lock so it resumes exactly once, and cancels the other: the timer stops sleeping
the moment the work answers. It sits inside `withTaskCancellationHandler`, so cancelling the caller
resumes it at once with `CancellationError` instead of waiting out the call.

The file exists twice, byte for byte, in the widget and in the module, because neither binary can
compile the other's sources. `release.test.ts` compares the two, and `./scripts/test-weather` runs
the race with real, short timeouts against a call that ignores cancellation.

## Which day is today

WeatherKit's daily forecast hands over a `Date` for the midnight that starts each day, and no time
zone at all. Which midnight is undocumented. The one public report (Apple Developer Forums thread
781819) says it is the **device's**: a phone in UTC+8 got Tokyo's and New York's days both starting
at UTC+8 midnights.

The widget needs that zone for three things: the weekday labels, the moment the strip shifts left,
and whether the current reading still belongs to the first column. So it reads the zone off the
dates. Any offset that makes the first day start at 00:00 qualifies, which pins it to within a whole
day: -11h and +13h both put midnight at 11:00 UTC. The device's own offset wins that tie when it is
one of the two, which is always the case if the report is right; otherwise the candidate nearer the
place's solar time does. That last rule is wrong only for the few zones across the date line from
their longitude (Samoa, Tonga, eastern Kiribati), and even there only the labels move: midnight is
the same instant under both candidates, so the strip shifts at the right moment.

The days are then stored at local **noon**, as before: twelve hours of slack in each direction, so a
zone mistake anywhere downstream still lands each label on the right day. The cache's shape did not
change, so a cache an older build wrote still decodes after an update.

## The mark, and where the link can go

WeatherKit's terms require the Apple Weather mark wherever its data is shown, and a link to its other
data sources. The terms name apps and websites and say nothing about widgets; a 2023 rejection on
the forums passed once the mark was on every view showing weather data, so the widget carries it.

- **The widget** draws the text form, `"\u{F8FF} Weather"`. U+F8FF is the Apple logo in Apple's
  system fonts. Text takes the theme's colour on either background and needs no asset. It is drawn
  with `Text(verbatim:)`, so the build does not extract a trademark into the string catalog.
- **The mark is localized, by Apple.** On a pt-BR phone the image `attribution` serves reads
  "\u{F8FF} Tempo", the Weather app's name there; the 159 by 42 pixel `combined-mark-light.png`
  cached on the test phone says exactly that. So the widget's text form, and the screen's
  fallback, use the Weather app's name in the app's language: Weather, Tempo, Tiempo, 天気.
- **The link** cannot live on the widget. A widget cannot open a web page, only its own app, so the
  whole widget opens the Weather screen and the link sits there.
- **The app** asks `WeatherService.shared.attribution` for the combined mark's light and dark image
  URLs and the legal page, downloads both images into Application Support, and keeps the metadata in
  its own standard defaults (not the App Group: that suite's keys have one writer each). It
  refreshes weekly. Stored paths are file NAMES, never absolute paths, because the app's container
  moves on every update. Until the first fetch succeeds the screen draws the text form and links
  Apple's data-source page.

## City search is two calls

`MKLocalSearch` answers "Springfield" with one place, Missouri. It is built to find the best match,
not to list candidates. `MKLocalSearchCompleter` lists them (Springfield MO, IL, NJ, MA, England),
but with a title and a subtitle and no coordinates. So the module does what Apple's own apps do:
the completer fills the list, and only the row the user taps is resolved, with
`MKLocalSearch.Request(completion:)`, into a place with coordinates.

Three things about that are easy to get wrong:

- **The completer is a delegate, not an async function, and there is one of it.** MapKit means a
  completer to live as long as the search field and be fed fragments, so it can throttle and refine
  on its own. `CitySearch.swift` keeps one, with at most one continuation waiting on it; a newer
  query settles the older one as superseded (JS has dropped that answer already). One trap: setting
  the same `queryFragment` again calls nothing back, after an answer, a failure or a `cancel()`
  alike. A repeated query that was answered is served from `results`; one that failed or timed out
  is asked afresh by setting `""` and then the query in the same turn, which gets exactly one
  callback. A bare `""` must never be left set: MapKit answers it later with an error (code 5) that
  would land on the next search. The protocol
  carries no actor annotation, so the conformance is `@preconcurrency` on a `@MainActor` class.
- **"Not found" is an answer.** The completer can report `MKError.placemarkNotFound`; that is an
  empty list ("no city matched"), never "could not reach the search".
- **Answers arrive out of order.** JS shows the newest query's rows even when an older query
  finishes after it, so the module keeps the candidates of the last few searches, by id, rather
  than only the latest.

MapKit takes no locale. Results come in the phone's language, which is usually but not always the
language chosen inside TSP. `placemark` is deprecated from iOS 26 in favour of `location`, which iOS
17 lacks; at a 17.0 deployment target the deprecation does not fire.

## No location, on purpose

There is no CoreLocation anywhere. "Use my location" was considered and left out: it is a
permission prompt in an app whose pitch is that it asks for nothing, a purpose string in four
languages, a denied state to design, and a reverse-geocoding API that is itself mid-migration
(`CLGeocoder` deprecated in iOS 26, its MapKit replacement iOS 26 only). Typing a city is one
search. With no city set, the widget says so and makes no call.
