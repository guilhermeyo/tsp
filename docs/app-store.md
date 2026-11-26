# App Store

Everything needed to put TSP on the App Store: what the build is, the metadata to paste into App
Store Connect in English and Brazilian Portuguese, the privacy and export answers derived from the
code, and the steps that only a person with the account can do.

Nothing here has been uploaded or published. The archive and the export were run locally to prove
the build is uploadable; see "Verified" at the end.

---

## The build

| | App | Widget extension |
| --- | --- | --- |
| Bundle id | `com.guilherme44.tsp` | `com.guilherme44.tsp.widget` |
| Display name | TSP | TSP |
| Version | 1.0.0 (`MARKETING_VERSION`) | 1.0.0 |
| Build | 1 (`CURRENT_PROJECT_VERSION`) | 1 |
| Devices | iPhone only (`TARGETED_DEVICE_FAMILY = 1`) | iPhone only |
| Minimum iOS | 17.0 | 17.0 |
| Signing | Unio Innovation Ltda, `QLS3CMFZ92`, automatic | same |
| App Group | `group.com.guilherme44.tsp` | same |

**Why the bundle id changed now.** The app shipped to devices as `com.guilherme44.simple-phone-rn`,
named after the React Native port rather than the product. Nothing was published under it, so this
is the last moment the change is free: after the first upload the bundle id is permanent. The App
Group did not change from the Unio development build (`com.guilherme44.simple-phone-rn`, signed by
Unio), which is what lets a phone carrying that build hand its data to the new one: both are signed
by the same team, so both can open the group. A free-team build from before the move to Unio uses
`group.com.guilherme44.simple-phone` and cannot share anything with this one; see the README,
"Installing over the free-team build".

**Why iOS 17.** `containerBackground(for: .widget)` and `contentMarginsDisabled()` are iOS 17 APIs
and the widget is built on both (`docs/native-notes.md`, part 1), and the Expo module's
`Locale.measurementSystem` is iOS 16. The app, the widget, the Podfile platform and the module's
podspec all say 17.0.

**Why iPhone only.** It is a home-screen launcher for a phone, and the relay cover is laid out for
one. In App Store Connect, under Pricing and Availability, also untick "Make this app available on
Mac (Apple silicon)" and the Apple Vision Pro equivalent: both would offer a widget launcher where
there is no home screen for it.

`src/store/__tests__/release.test.ts` pins every value in the table above against the Xcode project,
both Info.plists, `app.json` and both privacy manifests, so a drift fails `npm test`.

### Releasing a new version

1. Bump `MARKETING_VERSION` (a new version) or `CURRENT_PROJECT_VERSION` (a new build of the same
   version) in **all four** build configurations, app and widget, Debug and Release. Also bump
   `version` in `app.json`, which is what the hub's footer prints. The release test fails until all
   of them agree.
2. `npx tsc --noEmit && npm test && npm run lint && ./scripts/test-relay-gate`
3. Archive and export:

```bash
xcodebuild -workspace ios/SimplePhone.xcworkspace -scheme SimplePhone \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath /tmp/tsp-archive/TSP.xcarchive -allowProvisioningUpdates archive

PATH=/usr/bin:/bin:/usr/sbin:/sbin xcodebuild -exportArchive \
  -archivePath /tmp/tsp-archive/TSP.xcarchive -exportPath /tmp/tsp-export \
  -exportOptionsPlist ios/ExportOptions.plist -allowProvisioningUpdates
```

**The `PATH` on the export is not decoration.** The export copies the app with `/usr/bin/rsync -E`,
and the far side of that copy runs whichever `rsync` comes first on `PATH`. On this machine that is
Homebrew's rsync 3.x, which does not know Apple's `-E`, and the export dies with nothing but
`error: exportArchive Copy failed`. The real message is in the `IDEDistributionPipeline.log` of the
`.xcdistributionlogs` folder the export prints: `--extended-attributes: unknown option`. Xcode's
Organizer is not affected, because it does not inherit a shell's `PATH`.

`ios/ExportOptions.plist` exports for App Store Connect into a local `.ipa` and does not upload.
To upload, either open the archive in Xcode's Organizer and choose Distribute App, or change
`destination` from `export` to `upload` in a copy of that plist. Both need the account signed in
to Xcode.

`-allowProvisioningUpdates` lets `xcodebuild` create the distribution certificate and the two App
Store profiles on the first run.

---

## App Store Connect metadata

Primary language: **English (U.S.)**, with a **Portuguese (Brazil)** localization. The app itself
also speaks Spanish and Japanese; those storefronts fall back to English until their metadata is
written.

Character limits are Apple's; the counts in brackets were measured.

### Name (30)

| en-US | pt-BR |
| --- | --- |
| TSP: The Simple Phone [21] | TSP: The Simple Phone [21] |

The brand is not translated anywhere in the product, so it is not translated here either. If the
name is taken, `TSP Launcher` [12] is the fallback.

### Subtitle (30)

| en-US | pt-BR |
| --- | --- |
| Your apps as a calm text list [29] | Seus apps numa lista calma [26] |

### Promotional text (170)

**en-US** [149]

> A home screen that asks nothing of you. Your apps become a short list of names, and every launch
> passes through one line worth a second of your time.

**pt-BR** [142]

> Uma tela inicial que não pede nada de você. Seus apps viram uma lista curta de nomes, e cada
> abertura passa por uma frase que vale um segundo.

### Description (4000)

**en-US**

```
TSP turns your home screen into a short list of names. No icons, no badges, no grid. You tap a name, and the app it points at opens.

THE WIDGETS
• A text-only launcher in small, medium and large sizes.
• A five-day weather strip, in one line, for the city you choose.
• Dark or light, four typefaces, four sizes, aligned left, centre or right.

A PHRASE BETWEEN TAPS
iOS always opens a widget's own app before the app you tapped. TSP fills that moment instead of hiding it: a phrase, held for as long as you choose, and then you arrive. Twenty attributed lines ship in each language, and you can write your own.
Touch the screen and the phrase waits for you. Drag down to keep it. Drag sideways to go on.

IT ASKS FOR NOTHING
No account, no ads, no tracking, no location permission. Your list stays on your phone. The forecast comes from Open-Meteo, for the city you choose: TSP can suggest one from your network, never from GPS.

FOUR LANGUAGES
English, Português, Español and 日本語: the interface, the names of the bundled apps, the phrases and the weekday names in the weather widget.

TSP is open source, under the MIT licence.
```

**pt-BR**

```
O TSP transforma a sua tela inicial numa lista curta de nomes. Sem ícones, sem notificações vermelhas, sem grade. Você toca num nome e o app abre.

OS WIDGETS
• Um launcher só de texto, nos tamanhos pequeno, médio e grande.
• Uma faixa com a previsão de cinco dias, numa linha só, para a cidade que você escolher.
• Escuro ou claro, quatro fontes, quatro tamanhos, alinhado à esquerda, ao centro ou à direita.

UMA FRASE ENTRE OS TOQUES
O iOS sempre abre o app do widget antes do app que você tocou. O TSP preenche esse momento em vez de escondê-lo: uma frase, pelo tempo que você escolher, e depois você chega. São vinte frases com autor em cada idioma, e você pode escrever as suas.
Toque na tela e a frase espera por você. Arraste para baixo para guardá-la. Arraste para o lado para seguir.

NÃO PEDE NADA
Sem conta, sem anúncios, sem rastreamento, sem permissão de localização. A sua lista fica no seu celular. A previsão vem do Open-Meteo, para a cidade que você escolher: o TSP pode sugerir uma a partir da sua rede, nunca do GPS.

QUATRO IDIOMAS
Português, English, Español e 日本語: a interface, os nomes dos apps sugeridos, as frases e os dias da semana no widget do tempo.

O TSP tem código aberto, sob a licença MIT.
```

### Keywords (100, comma separated, no spaces after commas)

| | |
| --- | --- |
| en-US [87] | `launcher,minimal,minimalist,widget,dumbphone,focus,home screen,text,quotes,weather,calm` |
| pt-BR [86] | `launcher,minimalista,widget,foco,tela inicial,texto,frases,clima,celular simples,calma` |

The name and the subtitle are indexed on their own, so none of their words are repeated here.

### Categories

- Primary: **Productivity**
- Secondary: **Lifestyle**

### Age rating

Answer **None** or **No** to every question. There is no user-generated content shared with other
people, no messaging, no advertising, no gambling, no web browser inside the app (a row can open
Safari, which is Safari's own rating), no medical or mature content, and no in-app purchases.
Expected rating: **4+**.

### Copyright

```
2026 Unio Innovation Ltda
```

### URLs

| | Needed | Proposal |
| --- | --- | --- |
| Support URL | **Required** | `https://guilherme44.com/tsp/` |
| Privacy Policy URL | **Required** (every app) | `https://guilherme44.com/tsp/privacy/` |
| Marketing URL | Optional | `https://github.com/guilhermeyo/tsp` |

The two pages do not exist yet. The blog (`guilherme44/`, Zola, in the lifestyle workspace) is the
natural home. The support page needs no more than what TSP is, how to add the widget, and a contact
address. A draft of the privacy page is below.

### Content rights

"Does your app contain, show, or access third-party content?" **Yes**: forecast data from
Open-Meteo, whose DATA is CC BY 4.0 and attributed in the app's hub, and short quotations, each
attributed to its author. Then answer that you have the rights to use it. Two items need the
owner's decision before that answer is true: the quotations, and the terms of the free weather API,
which are a separate question from the data's licence (see "Review risks").

---

## App Privacy (the nutrition label)

Derived from the code, not from intentions. TSP itself runs no server, has no analytics, no crash
reporter, no advertising SDK and no account, so nothing reaches its developer. It does send requests
to three third-party services, and Open-Meteo states that it records IP addresses and request URLs
to monitor API use. Apple counts data that third-party partners can keep, so the honest label is:

**Data collection: Yes.** One data type:

| Data type | Used for | Linked to the user | Used for tracking |
| --- | --- | --- | --- |
| Location > **Coarse Location** | App Functionality | No | No |

What that covers, all of it at city level and none of it precise:

- The city name the user types into the weather search, sent to `geocoding-api.open-meteo.com`.
- The chosen city's coordinates, rounded to two decimals (about a kilometre), sent to
  `api.open-meteo.com` by the widget and by the in-app preview.
- The first time the Weather screen is opened with no city set, the app asks `ipwho.is` (falling
  back to `get.geojs.io`) for the city of the network address, to suggest one. No location
  permission is requested and none is used.

Everything else is **not collected**: the app list, the phrases, the theme and the counters live
in the App Group on the device and are never sent anywhere. **Tracking: No.**
`NSPrivacyTracking` is false and there are no tracking domains.

Both privacy manifests (`ios/SimplePhone/PrivacyInfo.xcprivacy` and
`ios/SimplePhoneWidget/PrivacyInfo.xcprivacy`) declare exactly this, plus the required-reason APIs:

| API category | Reasons | Why |
| --- | --- | --- |
| User defaults | `CA92.1`, `1C8F.1` | The app's own defaults, and the App Group suite shared with the widget |
| File timestamp | `C617.1` | React Native and its third-party pods (app only) |
| System boot time | `35F9.1` | React Native's timing (app only) |
| Disk space | `E174.1` | expo-file-system, which Expo itself depends on (app only) |

The widget declares only user defaults. The pods' own manifests are bundled too
(`EXConstants`, `ExpoFileSystem`, `ExpoSystemUI`, `React-Core`, `React-cxxreact`, `React-timing`).

### Privacy policy, a draft to publish

**English**

> **TSP: privacy**
>
> TSP has no account, no advertising, no analytics and no tracking, and its developer runs no
> server. Your list of apps, your phrases and your settings are stored on your iPhone, in a space
> shared only between TSP and its widget, and are never sent anywhere.
>
> The weather widget needs a city. When you search for one, the name you type is sent to
> Open-Meteo's geocoding service. The forecast is then requested from Open-Meteo with that city's
> coordinates, rounded to about a kilometre. The first time you open the Weather screen without a
> city, TSP asks ipwho.is (or, if it does not answer, geojs.io) which city your network address
> belongs to, so it can suggest one. TSP never asks for your location and never uses GPS.
>
> Those services receive your IP address with each request, as every website does, and Open-Meteo
> states that it records IP addresses and request URLs to monitor use of its API. Their own
> policies apply: open-meteo.com/en/terms, ipwho.is, geojs.io.
>
> Turning the weather widget off stops every one of these requests.
>
> Questions: [contact address].
>
> Unio Innovation Ltda, 2026.

**Português (Brasil)**

> **TSP: privacidade**
>
> O TSP não tem conta, anúncios, métricas de uso nem rastreamento, e o desenvolvedor não mantém
> servidor algum. A sua lista de apps, as suas frases e as suas configurações ficam no seu iPhone,
> num espaço compartilhado apenas entre o TSP e o widget dele, e nunca são enviadas a lugar nenhum.
>
> O widget do tempo precisa de uma cidade. Quando você procura uma, o nome digitado é enviado ao
> serviço de busca de cidades do Open-Meteo. A previsão é então pedida ao Open-Meteo com as
> coordenadas dessa cidade, arredondadas a cerca de um quilômetro. Na primeira vez que você abre a
> tela do Tempo sem cidade definida, o TSP pergunta ao ipwho.is (ou, se ele não responder, ao
> geojs.io) a cidade do seu endereço de rede, para sugerir uma. O TSP nunca pede a sua localização
> e nunca usa GPS.
>
> Esses serviços recebem o seu endereço IP a cada pedido, como qualquer site, e o Open-Meteo
> informa que registra endereços IP e URLs dos pedidos para monitorar o uso da API. Valem as
> políticas deles: open-meteo.com/en/terms, ipwho.is, geojs.io.
>
> Desligar o widget do tempo interrompe todos esses pedidos.
>
> Dúvidas: [endereço de contato].
>
> Unio Innovation Ltda, 2026.

---

## Export compliance

`ITSAppUsesNonExemptEncryption` is `false` in the app's Info.plist, so App Store Connect asks
nothing at upload. That is accurate: the only encryption is HTTPS through Apple's own networking
(`URLSession`, and `fetch`, which React Native implements on top of it), and `expo-crypto` is used
only to generate UUIDs. No custom or proprietary cryptography, no encryption of user data.

---

## Screenshots

App Store Connect requires the **6.9"** set (1320 x 2868, or 1290 x 2796) and scales it down for
smaller iPhones. The **6.5"** set (1284 x 2778, or 1242 x 2688) is optional and worth adding only if
the scaled ones look soft. Portrait, up to ten per set. iPhone only, so no iPad set.

In order, because the first two are all most people see:

1. **The home screen** with the launcher widget (large) and the weather strip above it, in dark.
   This is the product; `docs/screenshots/home.png` is the reference.
2. **The relay cover**: one phrase, centred, with its author, mid-countdown.
3. **Apps**: the live widget preview above the reorderable list.
4. **Phrases**: the switch, the durations, the attributed list.
5. **Weather**: the forecast preview and the city search.
6. **Appearance**: the preview in light, with another typeface.
7. **Language**: the four endonyms.

The home screen and the cover can only be captured on a device or a simulator with the widget
placed: `xcrun simctl io booted screenshot home.png` on an iPhone 17 Pro Max simulator gives the 6.9"
size directly. The cover can be raised in the simulator with
`xcrun simctl openurl booted 'simplephonern://open?u=calshow%3A%2F%2F'` after adding Calendar from the
catalog (the relay only opens targets that are configured; see `RelayAllowance`). For pt-BR, switch
the app's language and the simulator's, and capture the same seven.

---

## Notes for App Review

Paste into App Review Information > Notes:

```
TSP is a minimal home-screen launcher. The product is the widget; the app is the editor for it. There is no account, no sign-in and no purchase.

To review:
1. Open TSP once. It seeds a short list of apps (messages, whatsapp, waze, music) named in the device's language.
2. Long-press the home screen, tap Edit, then Add Widget, and choose TSP. Add "TSP - The Simple Phone" in any size and, optionally, "TSP - Weather" (medium).
3. Tap "messages" in the widget first (or its name in the device's language: "mensagens", "mensajes", "メッセージ"): Messages is on every iPhone. iOS always opens a widget's own app before anything else, so TSP appears for a moment, shows a short phrase, and then opens the app the name points to. This is how every widget that launches other apps works; TSP fills that moment with the phrase. Touching the phrase pauses it, dragging down keeps it on screen, dragging sideways continues.
4. A row whose app is not installed on the review device (WhatsApp or Waze, for example) shows an alert saying so, by design. Music opens too unless it was deleted from the device.

In the app: Apps (add, rename, reorder, delete, or choose from a catalog of common apps), Weather (type a city; data from Open-Meteo, attributed on the first screen), Phrases, Appearance and Language.
```

Leave the sign-in fields empty; there is nothing to sign in to.

---

## What is left, and only the owner can do it

1. **Settle the weather API terms** (see "Review risks"): ask Open-Meteo whether a free, ad-free
   app published by a company qualifies for the free API, or budget for its paid API; and read the
   ipwho.is and geojs.io free-tier terms. Do this before submitting, not after launch.
2. **Publish the two pages** (support and privacy) and put their URLs in App Store Connect.
3. **Agreements.** In App Store Connect > Business, confirm the Apple Developer Program License
   Agreement is accepted for the Unio account. A free app needs nothing else (no Paid Apps
   agreement, no tax or banking forms).
4. **Create the app record.** Apps > + > New App: platform iOS, name `TSP: The Simple Phone`,
   primary language English (U.S.), bundle id `com.guilherme44.tsp` (Xcode registered it on the
   first signed build), SKU `tsp-ios`, full access.
5. **Archive, then upload build 1.0.0 (1).** Archive from the commit you are submitting, at least
   the one named under "Verified" below, with the commands under "Releasing a new version". Do not
   upload an older archive: `/tmp` does not survive a reboot, and an archive from before the last
   native change is not the reviewed source. Then Xcode > Window > Organizer > that archive >
   Distribute App > App Store Connect > Upload. Wait for processing (usually under half an hour).
6. **TestFlight, internal.** Install the processed build from TestFlight on a phone, place the
   widget from the NEW app, tap a row. This is the first time the App Store signature meets the App
   Group on a real device; a development build proved the rest. Also check the relay allowance
   both ways, which no device has run yet: open
   `simplephonern://open?u=ichat%3A%2F%2F` (Messages opens behind a phrase) and
   `simplephonern://open?u=https%3A%2F%2Fexample.com` (TSP opens, Safari does not), for example
   from a note or with `xcrun devicectl device process launch --payload-url ...`.
7. **Fill the version page** with everything above: screenshots, promotional text, description,
   keywords, URLs, copyright, the build, age rating, App Privacy, review notes. Add the pt-BR
   localization with its own text and screenshots.
8. **Pricing and Availability**: Free. Untick Mac (Apple silicon) and Apple Vision Pro.
9. **Submit for review.** Choose manual release if you want to pick the day.

### Review risks, honestly

- **Guideline 4.2, minimum functionality.** A launcher is a thin app by Apple's standard. The
  widgets, the weather strip and the phrase cover are the argument against it, which is why the
  review notes walk through them.
- **The host-app flash** on every widget tap is unavoidable (README, "The relay story"). The notes
  explain it before the reviewer can read it as a bug.
- **Undocumented schemes.** `photos-redirect://` and `calshow://` are in the catalog (never in the
  defaults). They are in common use by launchers, and they are not the private Settings scheme Apple
  names in its rejections, but if a review objects to them, deleting those two catalog entries in
  `src/domain/catalog.ts` is the whole fix. `App-Prefs://` is already gone from everything that
  ships, and a test keeps it out.
- **The weather API's terms, not App Review's.** Open-Meteo's data is CC BY 4.0 and attributed,
  but its free API is for non-commercial use only, with "private or non-profit websites or apps
  that do not have subscriptions or advertising" as its examples, and this build is published by a
  company. That is an exposure from the day the app ships, not a rejection risk. Either get
  Open-Meteo's confirmation that a free, ad-free app qualifies, or move to their paid API (the
  `customer-api.open-meteo.com` host and a key, in `WeatherService.swift`, `geocoding.ts` and
  `WeatherPreviewCard.tsx`). The IP lookups, `ipwho.is` and `get.geojs.io`, have free-tier terms of
  their own that were not confirmed; dropping the first-city guess removes both.
- **A refused relay is silent.** A widget row tapped in the seconds after it was edited or deleted,
  while the widget still draws the old one, opens TSP instead of the old target
  (`docs/native-notes.md`, "Who the relay answers"). Rare, and deliberate.

---

## Verified

Checked on 2026-11-26, Xcode 27.2 (27B52). The archive below was built from commit `2be6bbf` with a
clean tree. Commits after it change only this file (`git diff --stat 2be6bbf..HEAD`).

- `npx tsc --noEmit`, `npm test` (366 tests, 9 suites), `npm run lint`, `./scripts/test-relay-gate`
  (192 cases): clean.
- **Archive** `/tmp/tsp-archive/TSP.xcarchive`, created 2026-11-26 23:04 UTC: `com.guilherme44.tsp`
  1.0.0 (1), arm64, minimum iOS 17.0, iPhone only. Its dSYM carries `RelayRoute.decide` and
  `RelayRoute.configuredTargets(fromJSON:)`, so it holds the current relay route. The app and
  `PlugIns/SimplePhoneWidget.appex` each carry their `PrivacyInfo.xcprivacy` and four lproj
  folders. Six pod privacy bundles and 8 embedded frameworks ship, and there are dSYMs for the app,
  the widget and every framework. The asset catalog holds AppIcon (no alpha) and the splash only.
  An earlier check of the same tree found no `App-Prefs`, `prefs:root` or Loupe string in the Hermes
  bundle or either binary, and the release test still guards that.
- **Export** `/tmp/tsp-export/SimplePhone.ipa`, 15.8 MB, with symbols. Both binaries are signed
  "Apple Distribution: Unio Innovation Ltda (QLS3CMFZ92)" and pass `codesign --verify --deep
  --strict`. The profiles are "iOS Team Store Provisioning Profile" with no device list,
  `get-task-allow` is false, and `group.com.guilherme44.tsp` is in both. Nothing was uploaded.
  `/tmp` does not survive a reboot: archive again before uploading (step 5).
- **Device** (iPhone 17 Pro, development signing, Release, from `2be6bbf`): installed beside the old
  `simple-phone-rn` app. The App Group container holds the user's data for the new id (5 apps,
  pt-BR, 20 phrases, city set, counters intact). An earlier build from this branch launched and
  stayed running. **This build could not be launched**: the phone was locked through five attempts
  between 20:05 and 20:08, and iOS refuses to launch an app on a locked device. So the relay
  allowance has still not been exercised on a device, either allowed or refused. The native suite
  covers it, and the TestFlight step (6) above says how to check both ways.
