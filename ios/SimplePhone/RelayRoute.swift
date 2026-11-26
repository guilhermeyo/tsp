import Foundation

/// A relay URL, from the moment it arrives to the one target it may open.
///
/// The whole decision lives here, and `Relay.handle` in AppDelegate only acts
/// on the answer. That split is the point: Foundation only and pure, so
/// `scripts/test-relay-gate` runs the exact decision the app runs, against
/// links built by the widget's own `DeepLink.launchURL`. A single `import
/// UIKit` here deletes that test, silently.
enum RelayRoute {
  /// Must equal `DeepLink.scheme` in the widget and `CFBundleURLSchemes` in
  /// Info.plist. See AGENTS.md, "The deep link scheme".
  static let scheme = "simplephonern"
  static let host = "open"
  static let queryKey = "u"

  /// What the relay will open, and the stored string it was matched as.
  struct Decision {
    let payload: String
    let target: URL
  }

  /// The target exactly as the widget encoded it, before it is parsed as a
  /// URL. Parses the RAW url: the payload is percent-encoded and carries its
  /// own query, so anything that decodes twice or splits on `&` mangles it.
  ///
  /// `DeepLink.launchURL` escapes everything but RFC 3986 unreserved
  /// characters and this decodes once, which is an exact inverse: the payload
  /// of a real tap is the stored `urlString`, scalar for scalar. The native
  /// suite proves it for strings chosen to break it.
  static func payload(from url: URL) -> String? {
    guard url.scheme == scheme,
          url.host == host,
          let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
          let raw = components.queryItems?.first(where: { $0.name == queryKey })?.value
    else { return nil }
    return raw
  }

  /// Every `urlString` in a stored `launcher_config`, in order, or none when
  /// nothing usable is there. A row without a string `urlString` is skipped,
  /// not fatal: one bad row must not turn every other row into a refusal.
  ///
  /// The key is the data contract's (AGENTS.md); read the wrong one and every
  /// row the user added is refused while the four bundled ones still open,
  /// which is why this lives here, where the native suite runs it.
  static func configuredTargets(fromJSON data: Data?) -> [String] {
    let root = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
    let apps = root?["apps"] as? [Any] ?? []
    return apps.compactMap { ($0 as? [String: Any])?["urlString"] as? String }
  }

  /// What to open for `url`, or nil when it is not a relay this app honours:
  /// not one of ours, a target the widget could not have linked, or one iOS
  /// could not parse. `configured` is every stored `urlString`.
  static func decide(_ url: URL, configured: [String]) -> Decision? {
    guard let payload = payload(from: url),
          RelayAllowance.permits(payload, configured: configured, ownScheme: scheme),
          let target = URL(string: payload)
    else { return nil }
    return Decision(payload: payload, target: target)
  }
}

/// Decides whether a relay URL may open what it carries.
///
/// The relay is a URL scheme, so ANY web page or app can hand it
/// `simplephonern://open?u=<anything>`, and the prompt the user answers names
/// this app, not the target. Opening `u` unexamined made the app an open
/// redirect onto every other app's deep links, the Shortcuts runner among
/// them. The widget is the only legitimate sender, and it can only ever have
/// linked a row the user configured or one of its own bundled fallbacks, so
/// those are the only targets honoured.
///
/// Compared as the exact stored string, never as a prefix or a scheme: a
/// configured `spotify://` must not vouch for every Spotify deep link.
///
/// Refusing is not a failure alert. The caller treats the URL as not a relay,
/// and the app simply opens.
///
/// KNOWN BEHAVIOR, accepted: the stored list is read at tap time, and a widget
/// timeline can still draw a row for a few seconds after it was edited or
/// deleted, because a reload is a request rather than a redraw. A tap in that
/// window is refused and the app opens instead of the old target, which looks
/// like the widget doing nothing. If that is ever seen in practice, the cheap
/// fix is a grace set holding the previous save's `urlString`s. Loosening the
/// comparison is not a fix. See `docs/native-notes.md`, "Who the relay
/// answers".
enum RelayAllowance {
  /// `BundledDefaults.apps` in the widget target, which this target cannot
  /// see. They are what the widget renders before the app has written a config
  /// and whenever it cannot read one. `src/domain/__tests__/bundledDefaults.test.ts`
  /// keeps the two lists equal.
  static let bundled: Set<String> = [
    "ichat://",
    "whatsapp-consumer://",
    "waze://",
    "music://",
  ]

  /// `configured` is every `urlString` in the stored config, empty when there
  /// is none. `ownScheme` is refused outright: a row pointing back at this app
  /// would open it while it is already open, and the relay would wait for a
  /// backgrounding that never comes, leaving the cover up.
  static func permits(_ payload: String, configured: [String], ownScheme: String) -> Bool {
    let scheme = payload.split(separator: ":", maxSplits: 1).first.map(String.init) ?? ""
    guard scheme.lowercased() != ownScheme.lowercased() else { return false }
    return bundled.contains(payload) || configured.contains(payload)
  }
}
