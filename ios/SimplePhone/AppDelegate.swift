internal import Expo
import React
import ReactAppDependencyProvider
import UIKit
import WidgetKit

/// The relay, handled in Swift before React Native exists.
///
/// A widget tap ALWAYS launches the widget's own host app; iOS offers no way
/// around that, so this app appearing for a moment is unavoidable. How LONG it
/// appears is not.
///
/// Handling the URL in JavaScript meant the whole React Native cold start --
/// Hermes, the bundle, Expo Router mounting, an effect firing -- had to finish
/// before the target app was even asked to open. The SwiftUI original had no
/// such tax: `onOpenURL` fires almost immediately. The port made the flash
/// worse, and this puts it back.
///
/// Both entry points call it from `SceneDelegate`, and JavaScript no longer
/// opens anything, so there is exactly one opener:
///   - cold launch: the URL arrives in `scene(_:willConnectTo:options:)`
///   - already running: `scene(_:openURLContexts:)`
/// The same tap delivered twice is one relay; see `RelayDelivery`.
enum Relay {
  static let scheme = "simplephonern"
  static let host = "open"
  static let queryKey = "u"

  /// The target exactly as the widget encoded it, before it is parsed as a
  /// URL. Twin of `DeepLink.target(from:)` in the widget. Parses the RAW url:
  /// the payload is percent-encoded and carries its own query, so anything
  /// that decodes twice or splits on `&` mangles it.
  static func payload(from url: URL) -> String? {
    guard url.scheme == scheme,
          url.host == host,
          let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
          let raw = components.queryItems?.first(where: { $0.name == queryKey })?.value
    else { return nil }
    return raw
  }

  /// Returns true when `url` was ours, whether or not the target opened.
  ///
  /// A relay for a target the widget could not have linked is NOT ours: it
  /// goes on to JavaScript like any other URL, where it opens nothing. See
  /// `RelayAllowance`.
  @discardableResult
  static func handle(_ url: URL, window: UIWindow?) -> Bool {
    guard let payload = payload(from: url),
          let target = URL(string: payload),
          RelayAllowance.permits(payload, configured: QuoteCatalog.configuredTargets(),
                                 ownScheme: scheme)
    else { return false }

    // BOTH of these are synchronous, before any main-queue hop, and that is the
    // point. `beginRelay` closes the window in which a `didBecomeActive` could
    // tear the cover down, and the cover itself is up before this callout
    // returns -- painted by UIKit over the launch image on a cold start, with
    // React Native still booting behind it. Doing any of it in JavaScript would
    // have meant waiting out the whole cold start before the user saw a word.
    //
    // A repeat delivery of the tap just accepted is still ours, so it is not
    // forwarded to JavaScript, but it must not start a second relay.
    guard QuoteScreen.beginRelay(for: url) else { return true }
    let hold = QuoteScreen.cover(in: window)

    // The OPEN is what waits a runloop turn: this also runs during
    // `scene(_:willConnectTo:options:)`, where opening synchronously is too
    // early for LaunchServices.
    DispatchQueue.main.async {
      // "Instant" means the moment the cover is actually on screen, not zero.
      // On a warm relay the cover has been up since the last backgrounding, so
      // `afterPresented` fires immediately and there is no wait at all.
      QuoteScreen.afterPresented {
        // The hold is timed from the frame, not from before it, so the number
        // the user picked is the number of seconds they actually get. Zero is
        // not special-cased here any more: `scheduleOpen` ticks synchronously
        // for it, so the instant path is as fast as it ever was and still
        // stops under a finger.
        QuoteScreen.scheduleOpen(after: hold, target: target) {
          open(target, window: window)
        }
      }
    }
    return true
  }

  private static func open(_ target: URL, window: UIWindow?) {
    // Free refresh for the weather widget, and the highest-leverage one
    // available. WidgetKit's daily budget is only charged for reloads requested
    // while the app is in the BACKGROUND, and a relay means the user just
    // tapped a widget, so the app is foregrounded right now. Every launcher tap
    // therefore nudges the forecast along at no cost to the 45-minute schedule.
    //
    // The kind string is spelled out because `DeepLink` lives in the widget
    // target and is not compiled into the app. It must match
    // WeatherWidget.swift exactly; a typo here fails silently, which is the
    // worst that can happen — this is an accelerator, not a correctness
    // requirement, and it can be deleted without breaking anything.
    WidgetCenter.shared.reloadTimelines(ofKind: "SimplePhoneWeather")

    // No `releaseHold` here. The relay is released when the app has actually
    // LEFT (`sceneDidEnterBackground`), or below when the open failed.
    // Releasing at the call site left the handoff itself unguarded, so an
    // activation landing mid-handoff could pull the cover down and show the
    // list.
    UIApplication.shared.open(target, options: [:]) { success in
      guard !success else { return }
      // The app is staying put, so the cover has to come down: it is above the
      // window the alert is presented into, and nothing else would ever remove
      // it -- no backgrounding means no foregrounding means no dismiss.
      QuoteScreen.dismissForFailure()
      presentFailure(target, window: window)
    }
  }

  /// The original swallowed failure, so a row for an app you do not have simply
  /// did nothing. That silence is indistinguishable from opening the wrong app
  /// or from a scheme Apple changed, and diagnosing it costs hours.
  private static func presentFailure(_ target: URL, window: UIWindow?) {
    // The copy comes from the relay block in `quotes.json`, which is already a
    // resource of this target, rather than from a JavaScript catalog: this runs
    // on a cold launch where React Native may not have a bridge yet, so there is
    // nothing on the JS side to ask.
    //
    // The URL is SUBSTITUTED into the sentence, not concatenated around it. The
    // Japanese line puts the whole explanation before the URL, which no amount
    // of prefix-plus-suffix can express.
    let strings = QuoteCatalog.relayStrings(language: QuoteCatalog.configuredLanguage())
    let alert = UIAlertController(
      title: strings["title"],
      message: strings["body"]?.replacingOccurrences(of: "%@", with: target.absoluteString),
      preferredStyle: .alert)
    // The only literal left, and it is the one that has to survive a missing
    // resource: an action with no title is a button the user cannot read, on an
    // alert with no other way out.
    alert.addAction(UIAlertAction(title: strings["ok"] ?? "OK", style: .default))

    var presenter = window?.rootViewController ?? QuoteScreen.failurePresenter()
    while let presented = presenter?.presentedViewController {
      presenter = presented
    }
    presenter?.present(alert, animated: true)
  }
}

/// The process, not the screen. Under the scene lifecycle UIKit hands the
/// window, URLs and foreground/background to `SceneDelegate`, and stops calling
/// this class's own URL and lifecycle methods. What stays is what exists once
/// per process: the React Native factory, the Expo subscribers that hang off
/// `ExpoAppDelegate`, and the Linking path every non-relay URL still takes.
@main
class AppDelegate: ExpoAppDelegate {
  /// Owned by `SceneDelegate`, mirrored here because expo-system-ui and
  /// reanimated's keyboard observer read `UIApplication.delegate.window`.
  var window: UIWindow?

  var reactNativeDelegate: ExpoReactNativeFactoryDelegate?
  var reactNativeFactory: RCTReactNativeFactory?

  /// Kept for `startReactNative`. Holds no URL; launch URLs arrive on the
  /// scene.
  private var launchOptions: [UIApplication.LaunchOptionsKey: Any]?

  public override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    let delegate = ReactNativeDelegate()
    let factory = ExpoReactNativeFactory(delegate: delegate)
    delegate.dependencyProvider = RCTAppDependencyProvider()

    reactNativeDelegate = delegate
    reactNativeFactory = factory
    self.launchOptions = launchOptions

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// What the first start put in its window: React Native's one `main`
  /// surface, kept for a scene that reconnects.
  private var rootViewController: UIViewController?

  /// Called by `SceneDelegate` once there is a window, which under the scene
  /// lifecycle is the earliest one can exist. `extra` carries what the scene
  /// delivered for launchOptions: the launch URL, a user activity.
  ///
  /// ONCE per process. UIKit can disconnect a background scene and connect a
  /// new one without ending the process, and starting again would mount a
  /// second `main` surface: the host is shared, the React tree is not, so every
  /// effect in the app (the config load and save among them) would run twice.
  /// A reconnect gets the surface that already exists.
  func startReactNative(in window: UIWindow, adding extra: [UIApplication.LaunchOptionsKey: Any]) {
    if let rootViewController {
      window.rootViewController = rootViewController
      window.makeKeyAndVisible()
      return
    }
    let options = (launchOptions ?? [:]).merging(extra) { _, scene in scene }
    reactNativeFactory?.startReactNative(
      withModuleName: "main",
      in: window,
      launchOptions: options.isEmpty ? nil : options)
    rootViewController = window.rootViewController
  }

  /// A URL that is not a relay. UIKit does not call
  /// `application(_:open:options:)` under scenes, so this is that route by
  /// hand: the Expo subscribers first (expo-linking keeps the initial URL Expo
  /// Router reads, and posts its url event), then React Native's Linking. A
  /// relay URL never gets here.
  @discardableResult
  func forwardToLinking(_ url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) -> Bool {
    super.application(UIApplication.shared, open: url, options: options)
      || RCTLinkingManager.application(UIApplication.shared, open: url, options: options)
  }

  /// Handoff, Spotlight and universal links: the
  /// `application(_:continue:restorationHandler:)` route, by hand.
  @discardableResult
  func forwardToLinking(_ userActivity: NSUserActivity) -> Bool {
    let result = RCTLinkingManager.application(
      UIApplication.shared, continue: userActivity, restorationHandler: { _ in })
    return super.application(
      UIApplication.shared, continue: userActivity, restorationHandler: { _ in }) || result
  }
}

class ReactNativeDelegate: ExpoReactNativeFactoryDelegate {
  // Extension point for config-plugins

  override func sourceURL(for bridge: RCTBridge) -> URL? {
    // needed to return the correct URL for expo-dev-client.
    bridge.bundleURL ?? bundleURL()
  }

  override func bundleURL() -> URL? {
#if DEBUG
    return RCTBundleURLProvider.sharedSettings().jsBundleURL(forBundleRoot: ".expo/.virtual-metro-entry")
#else
    return Bundle.main.url(forResource: "main", withExtension: "jsbundle")
#endif
  }
}
