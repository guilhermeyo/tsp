import UIKit

/// The app's one window scene, and since the scene lifecycle, every way in.
///
/// Not optional. An app built with the iOS 27 SDK and no scene manifest traps in
/// UIKit before any of its own code runs
/// (`_UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption`), and once
/// one is adopted UIKit stops calling the app delegate's URL and lifecycle
/// methods altogether. See `docs/native-notes.md`, "The scene lifecycle".
///
/// UIKit only, on purpose. React Native, the Expo subscribers and RN's Linking
/// stay in `AppDelegate`, which this calls into; what lives here is what needs
/// a scene: the window, both relay entry points, and the two moments the cover
/// is built around.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  private var app: AppDelegate? { UIApplication.shared.delegate as? AppDelegate }

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
             options connectionOptions: UIScene.ConnectionOptions) {
    guard let windowScene = scene as? UIWindowScene else { return }

    // On its scene from the start. A window with no scene is never put on
    // screen under this lifecycle, and `UIWindow(frame:)` makes exactly that.
    let window = UIWindow(windowScene: windowScene)
    self.window = window
    // expo-system-ui and reanimated's keyboard observer look the window up
    // through the app delegate.
    app?.window = window
    QuoteScreen.attach(hostWindow: window)

    // Cold launch, from a widget tap or anything else. The URL arrives here and
    // only here: `scene(_:openURLContexts:)` is not called for it.
    //
    // BEFORE React Native starts, deliberately. Window level is what decides
    // z-order, so both orders composite correctly, but starting React Native
    // can spin nested runloop turns in a Debug build (Metro fetch, the dev
    // loading view, LogBox) and each of those is a chance to commit a frame.
    // Covering first closes that gap for free.
    var launchOptions: [UIApplication.LaunchOptionsKey: Any] = [:]
    if let context = connectionOptions.urlContexts.first {
      // Handed to React Native too, so `Linking.getInitialURL()` reports a
      // launch URL. That includes a relay URL, which JavaScript must therefore
      // never act on: see the note at the top of `src/app/_layout.tsx`.
      // launchOptions holds one URL, so only one of them can be the initial.
      launchOptions[.url] = context.url
      if let source = context.options.sourceApplication {
        launchOptions[.sourceApplication] = source
      }
    }
    // Every context, the way `scene(_:openURLContexts:)` treats a warm launch.
    // A widget tap delivers exactly one; the loop is so the two entry points
    // cannot disagree about a second.
    for context in connectionOptions.urlContexts where !Relay.handle(context.url, window: window) {
      app?.forwardToLinking(context.url, options: Self.openOptions(context))
    }
    if let activity = connectionOptions.userActivities.first {
      // The dictionary an app-delegate launch carries for Handoff, Spotlight or
      // a universal link. RN's `Linking.getInitialURL()` takes the web page URL
      // from it when the type is web browsing. Latent while no associated
      // domains are signed, but the forwarding below happens before React
      // Native exists, so this is the only way a launch activity reaches it.
      launchOptions[.userActivityDictionary] = [
        "UIApplicationLaunchOptionsUserActivityKey": activity,
        UIApplication.LaunchOptionsKey.userActivityType.rawValue: activity.activityType,
      ]
    }
    for activity in connectionOptions.userActivities {
      app?.forwardToLinking(activity)
    }

    app?.startReactNative(in: window, adding: launchOptions)
  }

  /// Every URL that arrives while the app is running, which is every widget tap
  /// but the one that cold-launches it.
  ///
  /// A relay URL is handled natively and goes NO further: handing it to
  /// JavaScript as well would open the target a second time. A repeat delivery
  /// of the same tap, which this callout is known to make, is folded by
  /// `RelayDelivery` inside `Relay.handle`.
  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    for context in URLContexts where !Relay.handle(context.url, window: window) {
      app?.forwardToLinking(context.url, options: Self.openOptions(context))
    }
  }

  /// The scene is gone, though the process may not be: UIKit can disconnect a
  /// background scene to reclaim memory and connect a new one later. Its
  /// windows will never be on screen again, so nothing may keep using them.
  /// The cover least of all: a warm relay reuses the cover it finds, and one
  /// left on this scene would be drawn nowhere while the app list shows.
  func sceneDidDisconnect(_ scene: UIScene) {
    QuoteScreen.detach()
    // Frees React Native's surface for the window the next scene builds.
    window?.rootViewController = nil
    if app?.window === window {
      app?.window = nil
    }
    window = nil
  }

  func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
    app?.forwardToLinking(userActivity)
  }

  /// The cover has to come down when the user comes BACK, otherwise a stale
  /// line sits over the app list. Activation is the right moment: it covers
  /// returning from the target app, and it also covers the case where the
  /// target never opened. `activate` is a no-op while a relay is in flight.
  func sceneDidBecomeActive(_ scene: UIScene) {
    QuoteScreen.activate()
  }

  /// UIKit snapshots the scene "shortly after this method returns" and REPLAYS
  /// that image for the whole open animation the next time the app comes
  /// forward -- before any URL callout, before any of our code. Whatever is on
  /// screen when this returns is what the user watches during the next widget
  /// tap, so the cover goes up here and the snapshot is the phrase instead of
  /// the app list.
  ///
  /// Here and not on `UIApplication.didEnterBackgroundNotification`, which
  /// UIKit still posts: this method is the one the snapshot is documented
  /// against. No animation is started, per QA1838: the snapshot would catch a
  /// half-finished one.
  func sceneDidEnterBackground(_ scene: UIScene) {
    // Leaving IS the successful end of a relay. Released here rather than at
    // the `open` call so the guard covers the handoff itself.
    QuoteScreen.endRelay()
    QuoteScreen.cover(forSnapshot: true)
  }

  /// The scene's open options in the dictionary shape the app delegate
  /// callbacks used, which is what the Expo subscribers and RN's Linking take.
  private static func openOptions(_ context: UIOpenURLContext) -> [UIApplication.OpenURLOptionsKey: Any] {
    var options: [UIApplication.OpenURLOptionsKey: Any] = [.openInPlace: context.options.openInPlace]
    if let source = context.options.sourceApplication {
      options[.sourceApplication] = source
    }
    if let annotation = context.options.annotation {
      options[.annotation] = annotation
    }
    return options
  }
}
