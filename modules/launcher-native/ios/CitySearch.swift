import Foundation
import MapKit
import os

/// City search through Apple Maps, in two steps, the way MapKit intends it.
///
/// `MKLocalSearch` alone answers a city name with ONE place: "Springfield"
/// comes back as Missouri and nowhere else. `MKLocalSearchCompleter` lists the
/// candidates (a title, a subtitle, no coordinates), and only the one the user
/// taps is resolved into coordinates. Resolving every row up front would spend
/// five searches per keystroke pause against a throttled service.
///
/// The results are in the phone's language, not the app's own setting:
/// MapKit takes no locale. The two agree unless the user picked a different
/// language inside TSP.
@MainActor
final class CitySearch: NSObject {
  static let shared = CitySearch()

  private static let log = Logger(subsystem: "com.guilherme44.tsp", category: "city-search")

  /// Eight seconds for a search, the same budget the old network search had.
  /// A captive-portal Wi-Fi would otherwise leave the row spinning until iOS
  /// gives up a minute later. (The forecast allows ten: it is not typed.)
  private static let timeout: TimeInterval = 8
  private static let resultCount = 5

  /// One completer for the life of the app, as MapKit intends: it throttles
  /// and refines by itself, which a completer per query would throw away.
  private let completer = MKLocalSearchCompleter()
  /// The search waiting on the completer. At most one: a newer query
  /// supersedes it, and JS has already dropped the older answer by then.
  private var pending: CheckedContinuation<[MKLocalSearchCompletion], Error>?
  /// The fragment the completer last answered. Setting the SAME fragment
  /// again makes it call nothing back, so a repeated query is answered from
  /// `completer.results` instead of waiting out the timeout. Nil after a
  /// failure, a timeout or a newer query, when there is nothing to reuse.
  private var answered: String?

  /// The candidates recent searches returned, by the id JS was given. Kept
  /// across several searches rather than only the last, because answers can
  /// land out of order: JS shows the newest query's rows even when an older
  /// query finished after it.
  private var completions: [String: MKLocalSearchCompletion] = [:]
  private var order: [String] = []
  private var nextId = 0

  private struct Superseded: Error {}

  private struct Row: Encodable {
    let id: String
    let title: String
    let subtitle: String
  }

  private struct Found: Encodable {
    let status = "ok"
    let places: [Row]
  }

  private struct Resolved: Encodable {
    struct Place: Encodable {
      let name: String
      let latitude: Double
      let longitude: Double
    }

    let status = "ok"
    let place: Place
  }

  private struct Failed: Encodable {
    let status = "failed"
  }

  override private init() {
    super.init()
    completer.delegate = self
    // Addresses, which is where cities, regions and countries live. Points of
    // interest would offer a restaurant called "Tokyo".
    completer.resultTypes = .address
  }

  /// `{"status":"ok","places":[...]}`, or `{"status":"failed"}` when the
  /// search never answered. Never throws: JS has to tell "no such city" from
  /// "no network", and a rejection would erase that difference.
  ///
  /// No minimum length: 津 (Tsu) is a city of one character.
  func searchJSON(_ query: String) async -> String {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return jsonString(Found(places: [])) }

    do {
      let found = try await firstOf(timeout: Self.timeout, onTimeout: { Task { @MainActor in CitySearch.shared.abandon() } }) {
        try await CitySearch.shared.complete(trimmed)
      }
      let rows = found.prefix(Self.resultCount).map { completion -> Row in
        nextId += 1
        let id = String(nextId)
        completions[id] = completion
        order.append(id)
        return Row(id: id, title: completion.title, subtitle: completion.subtitle)
      }
      // A few searches' worth, so ids from a slow answer still resolve.
      while order.count > 40 {
        completions[order.removeFirst()] = nil
      }
      return jsonString(Found(places: Array(rows)))
    } catch is Superseded {
      return jsonString(Failed())
    } catch {
      Self.log.error("city search failed: \(String(describing: error), privacy: .public)")
      return jsonString(Failed())
    }
  }

  /// `{"status":"ok","place":{...}}` for a row a search returned, or
  /// `{"status":"failed"}`. The name is the place's own ("Joinville"), not the
  /// row's title ("Joinville - SC"): it is what the widget's owner reads.
  func resolveJSON(_ id: String) async -> String {
    guard let completion = completions[id] else { return jsonString(Failed()) }
    let search = MKLocalSearch(request: MKLocalSearch.Request(completion: completion))
    do {
      let response = try await firstOf(timeout: Self.timeout, onTimeout: { Task { @MainActor in search.cancel() } }) {
        try await search.start()
      }
      guard let item = response.mapItems.first else { return jsonString(Failed()) }
      // `placemark` is deprecated from iOS 26 in favour of `location`, which
      // iOS 17 does not have. The deprecation does not fire at this
      // deployment target.
      let coordinate = item.placemark.coordinate
      guard CLLocationCoordinate2DIsValid(coordinate) else { return jsonString(Failed()) }
      let name = item.name ?? item.placemark.locality ?? completion.title
      return jsonString(Resolved(place: .init(
        name: name, latitude: coordinate.latitude, longitude: coordinate.longitude)))
    } catch {
      Self.log.error("city resolve failed: \(String(describing: error), privacy: .public)")
      return jsonString(Failed())
    }
  }

  /// The completer's answer for `query`.
  private func complete(_ query: String) async throws -> [MKLocalSearchCompletion] {
    if query == answered, completer.queryFragment == query {
      return completer.results
    }
    return try await withCheckedThrowingContinuation { continuation in
      settle(.failure(Superseded()))
      pending = continuation
      answered = nil
      // The same fragment again calls nothing back: not after an answer, not
      // after a failure, not after `cancel()`. So the retry the failure message
      // asks for would wait out the timeout and fail again with the network
      // back. Setting "" and then the query in the same turn makes it ask
      // afresh, with exactly one callback. "" left on its own is answered later
      // with an error (MKError code 5) that would land on whichever search came
      // next, which is why it is never left there. Measured on MapKit.
      if completer.queryFragment == query { completer.queryFragment = "" }
      completer.queryFragment = query
    }
  }

  /// The deadline won: stop the completer. The fragment stays as it was;
  /// `complete` resets a repeated one itself.
  private func abandon() {
    completer.cancel()
    answered = nil
    settle(.failure(DeadlinePassed()))
  }

  private func settle(_ result: Result<[MKLocalSearchCompletion], Error>) {
    guard let pending else { return }
    self.pending = nil
    pending.resume(with: result)
  }
}

extension CitySearch: @preconcurrency MKLocalSearchCompleterDelegate {
  /// The completer may refine its answer more than once; the first one
  /// settles the search, and later ones only refresh `results`.
  func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
    answered = completer.queryFragment
    settle(.success(completer.results))
  }

  /// "Not found" is an answer, not a failure: the city does not exist.
  func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
    if (error as NSError).domain == MKErrorDomain,
       (error as NSError).code == Int(MKError.Code.placemarkNotFound.rawValue) {
      answered = completer.queryFragment
      settle(.success([]))
    } else {
      answered = nil
      settle(.failure(error))
    }
  }
}
