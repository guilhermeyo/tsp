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
final class CitySearch {
  static let shared = CitySearch()

  private static let log = Logger(subsystem: "com.guilherme44.tsp", category: "city-search")

  /// Eight seconds, as the forecast card allows. A captive-portal Wi-Fi would
  /// otherwise leave the row spinning until iOS gives up a minute later.
  private static let timeout: TimeInterval = 8
  private static let resultCount = 5

  /// The candidates recent searches returned, by the id JS was given. Kept
  /// across several searches rather than only the last, because answers can
  /// land out of order: JS shows the newest query's rows even when an older
  /// query finished after it.
  private var completions: [String: MKLocalSearchCompletion] = [:]
  private var order: [String] = []
  private var nextId = 0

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

  /// `{"status":"ok","places":[...]}`, or `{"status":"failed"}` when the
  /// search never answered. Never throws: JS has to tell "no such city" from
  /// "no network", and a rejection would erase that difference.
  func searchJSON(_ query: String) async -> String {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return jsonString(Found(places: [])) }

    let request = CompleterRequest()
    do {
      let found = try await firstOf(timeout: Self.timeout, onTimeout: { Task { @MainActor in request.cancel() } }) {
        try await request.run(trimmed)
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
}

/// One completer per search, so two searches in flight never share state.
@MainActor
private final class CompleterRequest: NSObject {
  private let completer = MKLocalSearchCompleter()
  private var continuation: CheckedContinuation<[MKLocalSearchCompletion], Error>?

  func run(_ query: String) async throws -> [MKLocalSearchCompletion] {
    try await withCheckedThrowingContinuation { continuation in
      self.continuation = continuation
      completer.delegate = self
      // Addresses, which is where cities, regions and countries live. Points
      // of interest would offer a restaurant called "Tokyo".
      completer.resultTypes = .address
      completer.queryFragment = query
    }
  }

  func cancel() {
    completer.cancel()
    finish(.failure(CancellationError()))
  }

  fileprivate func finish(_ result: Result<[MKLocalSearchCompletion], Error>) {
    guard let continuation else { return }
    self.continuation = nil
    completer.delegate = nil
    continuation.resume(with: result)
  }
}

extension CompleterRequest: @preconcurrency MKLocalSearchCompleterDelegate {
  /// The completer may refine its answer more than once; the first is enough.
  func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
    finish(.success(completer.results))
  }

  /// "Not found" is an answer, not a failure: the city does not exist.
  func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
    if (error as NSError).domain == MKErrorDomain,
       (error as NSError).code == Int(MKError.Code.placemarkNotFound.rawValue) {
      finish(.success([]))
    } else {
      finish(.failure(error))
    }
  }
}
