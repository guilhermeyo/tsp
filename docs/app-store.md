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
| Bundle id | `br.dev.unio.tsp` | `br.dev.unio.tsp.widget` |
| Display name | TSP | TSP |
| Version | 1.0.0 (`MARKETING_VERSION`) | 1.0.0 |
| Build | 1 (`CURRENT_PROJECT_VERSION`) | 1 |
| Devices | iPhone only (`TARGETED_DEVICE_FAMILY = 1`) | iPhone only |
| Minimum iOS | 17.0 | 17.0 |
| Signing | Unio Innovation Ltda, `QLS3CMFZ92`, automatic | same |
| App Group | `group.br.dev.unio.tsp` | same |
| WeatherKit | entitlement and app service | entitlement and app service |

**Why these ids.** Every id is under `br.dev.unio`, the publisher's domain (`unio.dev.br`)
reversed. Development builds reached devices as `com.guilherme44.simple-phone-rn` and then
`com.guilherme44.tsp`, with the group `group.com.guilherme44.tsp`. Nothing was uploaded under any of
them, so moving before the first upload was free; after it the bundle id is permanent. A phone with a
development build keeps its data by copying one plist into the new group before the new app's first
launch; see the README, "Moving a phone to a new group".

**Why iOS 17.** `containerBackground(for: .widget)` and `contentMarginsDisabled()` are iOS 17 APIs
and the widget is built on both (`docs/native-notes.md`, part 1), and the Expo module's
`Locale.measurementSystem` is iOS 16. The app, the widget, the Podfile platform and the module's
podspec all say 17.0.

**Why iPhone only.** It is a home-screen launcher for a phone, and the relay cover is laid out for
one. In App Store Connect, under Pricing and Availability, also untick "Make this app available on
Mac (Apple silicon)" and the Apple Vision Pro equivalent: both would offer a widget launcher where
there is no home screen for it.

**Why WeatherKit, in both.** The widget fetches the strip itself, in its own process, and the app
fetches the preview on the Weather screen. Each binary is signed with
`com.apple.developer.weatherkit`, and each App ID needs WeatherKit enabled twice in Certificates,
Identifiers & Profiles: under **Capabilities**, which automatic signing does on its own from the
entitlement, and under **App Services**, which is a separate switch. Apple's developer support says
a missing app service is the most common reason WeatherKit refuses every call. The refusal looks like
`WDSJWTAuthenticatorServiceListener.Errors Code=2` in the device log. No file in this repo can show
that switch, so it is an owner step below.

`src/store/__tests__/release.test.ts` pins every value in the table above against the Xcode project,
both Info.plists, `app.json`, both entitlements and both privacy manifests, so a drift fails `npm test`.

### Releasing a new version

1. Bump `MARKETING_VERSION` (a new version) or `CURRENT_PROJECT_VERSION` (a new build of the same
   version) in **all four** build configurations, app and widget, Debug and Release. Also bump
   `version` in `app.json`, which is what the hub's footer prints. The release test fails until all
   of them agree.
2. `npx tsc --noEmit && npm test && npm run lint && ./scripts/test-relay-gate && ./scripts/test-weather`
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
No account, no ads, no tracking, no location permission. Your list stays on your phone. The forecast comes from Apple Weather, for the city you choose, and TSP never looks up where you are.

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
Sem conta, sem anúncios, sem rastreamento, sem permissão de localização. A sua lista fica no seu celular. A previsão vem do Apple Weather, para a cidade que você escolher, e o TSP nunca procura saber onde você está.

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

| | Needed | en-US | pt-BR |
| --- | --- | --- | --- |
| Support URL | **Required** | `https://tsp.unio.dev.br/support/` | `https://tsp.unio.dev.br/pt-br/support/` |
| Privacy Policy URL | **Required** (every app) | `https://tsp.unio.dev.br/privacy/` | `https://tsp.unio.dev.br/pt-br/privacy/` |
| Marketing URL | Optional | `https://tsp.unio.dev.br/` | `https://tsp.unio.dev.br/pt-br/` |
| Terms of use | Not a field | `https://tsp.unio.dev.br/terms/` | `https://tsp.unio.dev.br/pt-br/terms/` |

Both URLs are per localization in App Store Connect, so the pt-BR localization gets the `/pt-br/`
pages. The site also has Spanish under `/es-es/`, for when an es-ES localization is added. The
terms page is linked from the site; App Store Connect has no field for it, and the app keeps
Apple's standard licence agreement unless a custom one is entered under App Information.

- **Contact address:** `contato@unio.dev.br`, also the address for App Review's contact.
- **Publisher:** Unio Innovation Ltda, CNPJ 59.984.493/0001-94, `https://unio.dev.br`.
- **The site** is Zola, in the `risecode/tsp-site` repository (`tsp-site/` in the lifestyle
  workspace). Its `config.toml` holds the contact address, the CNPJ and the App Store link, and its
  privacy and support pages are the published versions of the drafts below, which stay here as the
  record of what the app does. If the two ever disagree, the code decides and both get fixed.

### Content rights

"Does your app contain, show, or access third-party content?" **Yes**: forecast data from Apple
Weather through WeatherKit, licensed by the Apple Developer Program membership and attributed as its
terms require (the Apple Weather mark wherever the data is shown, and a link to its other data
sources under the preview), and short quotations, each attributed to its author. Then answer that
you have the rights to use it. The quotations are the one item that still needs the owner's
decision before that answer is true.

---

## App Privacy (the nutrition label)

Derived from the code, not from intentions. TSP itself runs no server, has no analytics, no crash
reporter, no advertising SDK and no account. Since the move to WeatherKit it also talks to no third
party: every request it makes goes through an Apple framework to an Apple service.

**Data collection: "No, we do not collect data from this app."** The label then reads **Data Not
Collected**.

Why that is the honest answer, from Apple's own definitions:

- Apple defines collecting as "transmitting data off the device in a way that allows you and/or your
  third-party partners to access it" beyond servicing the request, and third-party partners as
  "analytics tools, advertising networks, third-party SDKs, or other external vendors whose code
  you've added to your app". TSP has no server and no such partner, so nothing it sends can be
  accessed by its developer or a partner at all.
- What does leave the phone goes to Apple, through Apple's frameworks, and Apple's App Privacy page
  says, under "You use Apple frameworks or services, such as MapKit": "You are not responsible for
  disclosing data collected by Apple."
- WeatherKit's own terms: "Location information is used only to provide weather forecasts, is not
  associated with any personally identifiable information, and is never tracked between requests."

What leaves the phone, all of it at city level, and only for the city the user typed:

| What | To | Through |
| --- | --- | --- |
| The text typed into the city search | Apple Maps | MapKit (`MKLocalSearchCompleter`, `MKLocalSearch`) |
| The chosen city's coordinates, rounded to two decimals (about a kilometre) | Apple Weather | WeatherKit, from the widget and from the Weather screen's preview |
| A request for the Apple Weather mark and its legal link | Apple Weather | WeatherKit's attribution, then the two mark images from the URLs it names; at most once a week |

There is no location permission, no CoreLocation, no IP lookup and no request from JavaScript.
Until a city is chosen, nothing leaves the phone but the text typed into the search. With weather
turned off, neither the widget nor the Weather screen asks WeatherKit for anything. Everything else (the app list, the phrases, the theme, the counters,
the city itself) lives in the App Group on the device.
**Tracking: No.** `NSPrivacyTracking` is false and there are no tracking domains.

**If you would rather be conservative,** the defensible alternative is one data type, Location >
**Coarse Location**, used for App Functionality, not linked to the user, not used for tracking. That
is also the answer to give the day any non-Apple service receives the coordinates. To switch to it,
put the `NSPrivacyCollectedDataTypeCoarseLocation` entry back in both privacy manifests and change
the matching test in `release.test.ts`, so the label and the manifests keep agreeing. The privacy
policy below is true under either answer.

Both privacy manifests (`ios/SimplePhone/PrivacyInfo.xcprivacy` and
`ios/SimplePhoneWidget/PrivacyInfo.xcprivacy`) declare exactly this: an empty
`NSPrivacyCollectedDataTypes`, plus the required-reason APIs:

| API category | Reasons | Why |
| --- | --- | --- |
| User defaults | `CA92.1`, `1C8F.1` | The app's own defaults, and the App Group suite shared with the widget |
| File timestamp | `C617.1` | React Native and its third-party pods (app only) |
| System boot time | `35F9.1` | React Native's timing (app only) |
| Disk space | `E174.1` | expo-file-system, which Expo itself depends on (app only) |

The widget declares only user defaults. The pods' own manifests are bundled too
(`EXConstants`, `ExpoFileSystem`, `ExpoSystemUI`, `React-Core`, `React-cxxreact`, `React-timing`).

### Privacy policy, the draft behind `https://tsp.unio.dev.br/privacy/`

**English**

> **TSP: privacy**
>
> TSP has no account, no advertising, no analytics and no tracking, and its developer runs no
> server. Your list of apps, your phrases and your settings are stored on your iPhone, in a space
> shared only between TSP and its widget, and are never sent to us or to anyone else.
>
> The weather widget needs a city, and you choose it. TSP never asks for your location and never
> uses GPS. When you search for a city, the text you type is sent to Apple Maps to find matching
> places. The forecast is then requested from Apple Weather, through Apple's WeatherKit, with that
> city's coordinates rounded to about a kilometre. Apple states that location information sent to
> WeatherKit is used only to provide weather forecasts, is not associated with any personally
> identifiable information, and is never tracked between requests. Apple's privacy policy applies
> to those requests: apple.com/legal/privacy.
>
> No weather request is made before you choose a city, and none at all while the weather widget is
> turned off.
>
> Questions: contato@unio.dev.br.
>
> Unio Innovation Ltda (CNPJ 59.984.493/0001-94), 2026.

**Português (Brasil)**

> **TSP: privacidade**
>
> O TSP não tem conta, anúncios, métricas de uso nem rastreamento, e o desenvolvedor não mantém
> servidor algum. A sua lista de apps, as suas frases e as suas configurações ficam no seu iPhone,
> num espaço compartilhado apenas entre o TSP e o widget dele, e nunca são enviadas a nós nem a
> mais ninguém.
>
> O widget do tempo precisa de uma cidade, e quem escolhe é você. O TSP nunca pede a sua
> localização e nunca usa GPS. Quando você procura uma cidade, o texto digitado é enviado ao Apple
> Maps para encontrar os lugares correspondentes. A previsão é então pedida ao Apple Weather, pelo
> WeatherKit da Apple, com as coordenadas dessa cidade arredondadas a cerca de um quilômetro. A
> Apple declara que a localização enviada ao WeatherKit é usada apenas para fornecer a previsão do
> tempo, não é associada a nenhuma informação que identifique você e nunca é rastreada entre um
> pedido e outro. A política de privacidade da Apple vale para esses pedidos:
> apple.com/br/legal/privacy.
>
> Nenhum pedido de previsão é feito antes de você escolher uma cidade, e nenhum enquanto o widget
> do tempo estiver desligado.
>
> Dúvidas: contato@unio.dev.br.
>
> Unio Innovation Ltda (CNPJ 59.984.493/0001-94), 2026.

### Support page, the draft behind `https://tsp.unio.dev.br/support/`

**English**

> **TSP: support**
>
> TSP turns your home screen into a short list of app names, with a five-day weather strip if you
> want one.
>
> **Adding the widgets.** Open TSP once. Then touch and hold the home screen, tap Edit, then Add
> Widget, and choose TSP. "TSP - The Simple Phone" is the list, in small, medium or large. "TSP -
> Weather" is the forecast, in medium.
>
> **Choosing your apps.** In TSP, open Apps. Add a row, rename it, reorder it or delete it, or pick
> one from the catalog of common apps. The widget follows within a moment.
>
> **The phrase between taps.** iOS always opens a widget's own app before the app you tapped, so TSP
> fills that moment with a phrase. Touch the screen to pause it, drag down to keep it, drag sideways
> to go on. Choose how long it stays, or turn it off, in Phrases.
>
> **Weather.** In TSP, open Weather and type your city in the search field, then tap it in the list.
> To change it later, tap the city or "Change city" and search again. The widget says "set your
> city in TSP" until you choose one. The forecast comes from Apple Weather. TSP never asks for your
> location and never guesses it.
>
> **A row does nothing.** The app it points at is probably not installed, and TSP says so. Edit the
> row, or choose the app again from the catalog.
>
> **Contact:** contato@unio.dev.br. Privacy: tsp.unio.dev.br/privacy/. Terms:
> tsp.unio.dev.br/terms/.

**Português (Brasil)**

> **TSP: suporte**
>
> O TSP transforma a sua tela inicial numa lista curta de nomes de apps, com uma faixa de previsão
> de cinco dias se você quiser.
>
> **Adicionando os widgets.** Abra o TSP uma vez. Depois toque e segure na tela inicial, toque em
> Editar, depois em Adicionar Widget, e escolha TSP. "TSP - The Simple Phone" é a lista, nos tamanhos
> pequeno, médio ou grande. "TSP - Clima" é a previsão, no tamanho médio.
>
> **Escolhendo os seus apps.** No TSP, abra Apps. Adicione uma linha, renomeie, reordene ou apague,
> ou escolha uma no catálogo de apps comuns. O widget acompanha em instantes.
>
> **A frase entre os toques.** O iOS sempre abre o app do widget antes do app que você tocou, então o
> TSP preenche esse momento com uma frase. Toque na tela para pausar, arraste para baixo para
> guardá-la, arraste para o lado para seguir. Escolha quanto tempo ela fica, ou desligue, em Frases.
>
> **Clima.** No TSP, abra Clima, digite a sua cidade no campo de busca e toque nela na lista. Para
> trocar depois, toque na cidade ou em "Trocar cidade" e busque de novo. O widget mostra "defina sua
> cidade no TSP" até você escolher uma. A previsão vem do Apple Weather. O TSP nunca pede a sua
> localização e nunca tenta adivinhá-la.
>
> **Uma linha não abre nada.** O app para o qual ela aponta provavelmente não está instalado, e o
> TSP avisa. Edite a linha, ou escolha o app de novo no catálogo.
>
> **Contato:** contato@unio.dev.br. Privacidade: tsp.unio.dev.br/pt-br/privacy/. Termos:
> tsp.unio.dev.br/pt-br/terms/.

---

## Export compliance

`ITSAppUsesNonExemptEncryption` is `false` in the app's Info.plist, so App Store Connect asks
nothing at upload. That is accurate: the only encryption is the HTTPS inside Apple's own frameworks
(WeatherKit, MapKit, and the `URLSession` download of the Apple Weather mark), and `expo-crypto` is
used only to generate UUIDs. JavaScript makes no request of its own, which a release test pins. No
custom or proprietary cryptography, no encryption of user data.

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

**A first set exists**, captured on 2026-12-02 from the Release build in an iPhone 17 Pro Max
simulator (iOS 27.2) driven by XCUITest, with live WeatherKit data for São Paulo: the seven above
plus the hub, in English and in Portuguese, at 1320 x 2868, RGB, no alpha. They were left in
`/tmp/tsp-screens/appstore/` (with web-sized copies and a README beside them), which does not
survive a reboot; `docs/screenshots/` keeps the English ones at README size. The widgets were
placed through SpringBoard by the same UI test: long-press, Edit, Add Widget, search "TSP", page to
the size, Add Widget.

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

5. Weather needs a city, and nothing chooses one for you: until a city is set, the weather widget says "set your city in TSP". In the app, open Weather, type a city (for example "Cupertino") and tap it in the list. The forecast is Apple Weather, through WeatherKit. The Apple Weather mark and the "Other data sources" link sit under the forecast preview on that screen, and the widget carries the mark under its strip; tapping the widget opens that screen. TSP requests no location permission.

In the app: Apps (add, rename, reorder, delete, or choose from a catalog of common apps), Weather, Phrases, Appearance and Language.
```

Leave the sign-in fields empty; there is nothing to sign in to.

---

## What is left, and only the owner can do it

1. **Enable the WeatherKit app service on both App IDs**, `br.dev.unio.tsp` ("XC br dev unio tsp")
   and `br.dev.unio.tsp.widget` ("XC br dev unio tsp widget"), in Certificates, Identifiers &
   Profiles > Identifiers > the App ID > App Services tab > WeatherKit. Xcode registered both on
   2026-12-02, with the App Group and the WeatherKit *capability* ticked from the entitlements; the
   *app service* is a second switch automatic signing does not touch. Until it is on, every
   WeatherKit call fails with the 401 under "Verified". It was done for the development ids the same
   day and WeatherKit answered within minutes, so nothing else should be needed. While there, check
   that both App IDs list `group.br.dev.unio.tsp` under App Groups.
2. ~~Choose the contact address.~~ `contato@unio.dev.br`, in the drafts and the site.
3. **Publish the site** (`risecode/tsp-site`) at `https://tsp.unio.dev.br`, check that `/support/`,
   `/privacy/` and `/terms/` (and the `/pt-br/` ones) answer, and put the URLs above in App Store
   Connect. On 2026-12-02 the domain did not answer yet.
4. **Agreements.** In App Store Connect > Business, confirm the Apple Developer Program License
   Agreement is accepted for the Unio account. A free app needs nothing else (no Paid Apps
   agreement, no tax or banking forms).
5. **Create the app record.** Apps > + > New App: platform iOS, name `TSP: The Simple Phone`,
   primary language English (U.S.), bundle id `br.dev.unio.tsp` (Xcode registered it on the
   first signed build), SKU `tsp-ios`, full access. The SKU is internal to the account, never shown
   to anyone and unrelated to the bundle id, so it did not move with the ids.
6. **Archive, then upload build 1.0.0 (1).** Archive from the commit you are submitting, at least
   the one named under "Verified" below, with the commands under "Releasing a new version". Do not
   upload an older archive: `/tmp` does not survive a reboot, and an archive from before the last
   native change is not the reviewed source. Then Xcode > Window > Organizer > that archive >
   Distribute App > App Store Connect > Upload. Wait for processing (usually under half an hour).
7. **TestFlight, internal.** Install the processed build from TestFlight on a phone, place the
   widget from the NEW app, tap a row. This is the first time the App Store signature meets the App
   Group and WeatherKit on a real device; a development build proved the rest. Place the weather
   widget too and check it draws a strip with the Apple Weather mark under it. Also check the relay allowance
   both ways, which no device has run yet: open
   `simplephonern://open?u=ichat%3A%2F%2F` (Messages opens behind a phrase) and
   `simplephonern://open?u=https%3A%2F%2Fexample.com` (TSP opens, Safari does not), for example
   from a note or with `xcrun devicectl device process launch --payload-url ...`.
8. **Fill the version page** with everything above: screenshots, promotional text, description,
   keywords, URLs, copyright, the build, age rating, App Privacy, review notes. Add the pt-BR
   localization with its own text and screenshots.
9. **Pricing and Availability**: Free. Untick Mac (Apple silicon) and Apple Vision Pro.
10. **Submit for review.** Choose manual release if you want to pick the day.
11. **Watch the WeatherKit allowance** after launch, in the Apple Developer account. See "Review
    risks" for the arithmetic.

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
- **Weather attribution.** WeatherKit's terms require the Apple Weather mark and a link to its other
  data sources wherever its data is shown, and do not say where on a small surface. A 2023 review
  rejected an app that carried them only on a credits screen and passed it once the mark was on
  every view with weather data. TSP puts the mark under the widget's strip and under the in-app
  preview, with the link beside the latter; the widget cannot open a web page, and tapping it opens
  that screen. If a review still objects, the review notes already point at both.
- **The WeatherKit allowance, not App Review's.** The membership includes 500,000 calls a month,
  and unused calls do not roll over. The allowance belongs to the Unio membership, so any other Unio
  app that uses WeatherKit draws from the same pool. A phone with the weather widget makes at most
  one call an hour (`WeatherProvider.refreshInterval`; every placed copy shares the App Group cache),
  about 720 a month, so the included tier covers roughly 690 phones fetching around the clock. The
  Weather screen's preview adds a call only when its place has not been fetched in the last 30
  minutes since the app was opened (the memory is not kept across launches). Past the tier, Apple bills. **Owner decision before launch:** a two-hour refresh halves
  the widget's cost, and the strip's numbers are daily highs except today's current reading.
- **A refused relay is silent.** A widget row tapped in the seconds after it was edited or deleted,
  while the widget still draws the old one, opens TSP instead of the old target
  (`docs/native-notes.md`, "Who the relay answers"). Rare, and deliberate.

---

## Verified

Checked on 2026-12-02, Xcode 27.2 (27B52), with the final ids. The archive below was built from
commit `baa28fd` with a clean tree. Commits after it change only documentation and how a test
spells a pattern.

- `npx tsc --noEmit`, `npm test` (464 tests, 12 suites), `npm run lint`, `./scripts/test-relay-gate`
  and `./scripts/test-weather`: clean. No `open-meteo`, `ipwho` or `geojs` in shipped source or in
  the exported app, and no `com.guilherme44` either.
- **Archive** `/tmp/tsp-archive/TSP.xcarchive` and **export** `/tmp/tsp-export/SimplePhone.ipa`
  (15.9 MB, archived 22:46 UTC). The two binaries are `br.dev.unio.tsp` and
  `br.dev.unio.tsp.widget`, 1.0.0 (1), signed "Apple Distribution: Unio Innovation Ltda
  (QLS3CMFZ92)". They pass `codesign --verify --deep --strict`, carry "iOS Team Store Provisioning
  Profile"s, and have `com.apple.developer.weatherkit` true, `group.br.dev.unio.tsp`, and
  `get-task-allow` false. Nothing was uploaded. `/tmp` does not survive a reboot: archive again
  before uploading.
- **Device** (iPhone 17 Pro, development signing, Release, the build from `baa28fd`): `xcodebuild
  -allowProvisioningUpdates` registered both App IDs, the group and the WeatherKit capability, and
  both development profiles carry the group and the entitlement. The development build's data was
  copied into the new group before the first launch and came through intact (5 apps, pt-BR, city
  set, the phrase counters); the development build was then uninstalled. WeatherKit refuses the new
  App ID until its app service is on (owner step 1): at 22:43 UTC the Weather screen logged
  `[weather] WeatherKit forecast failed: ... Code=2 "WeatherKit could not generate an
  authentication token for br.dev.unio.tsp."`, HTTP 401.
- **The same switch, proven on the development ids** earlier that day: every call was refused with
  that 401 from 19:26 to 20:48 UTC. After the app service was enabled, around 21:00 UTC, the app
  logged `[weather] WeatherKit forecast: 10 days` from 21:04 UTC on every check, and the widget
  wrote `weather_cache` at 21:10:30 UTC with ten days, the day boundaries read as UTC-3, and today's
  current reading. The Weather screen shows the Apple Weather mark (Apple's pt-BR image reads
  "Tempo") and the "Other data sources" link to
  `https://weatherkit.apple.com/legal-attribution.html`.
