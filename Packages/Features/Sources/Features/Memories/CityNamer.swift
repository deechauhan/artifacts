import CoreLocation
import Foundation
import Geo
import MapKit

/// Names the city a trip was in (#277), with Apple Maps' reverse geocoding: only the trip's
/// place is sent, never a photo. Answers are remembered for the session, and lookups are spaced
/// out, since MapKit limits how often an app may ask.
@MainActor
enum CityNamer {
    private static var cache: [String: String?] = [:]
    private static var lastLookup = Date.distantPast
    /// The least time between two lookups.
    private static let spacing: TimeInterval = 0.6

    /// The city (or town, or village) at `point`, if Apple Maps knows one; nil when offline or at sea.
    static func city(at point: GeoPoint) async -> String? {
        let key = String(format: "%.2f,%.2f", point.latitude, point.longitude)
        if let known = cache[key] {
            return known
        }
        let wait = spacing - Date.now.timeIntervalSince(lastLookup)
        if wait > 0 {
            try? await Task.sleep(for: .seconds(wait))
        }
        lastLookup = .now
        let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
        guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
        let name = try? await request.mapItems.first?.addressRepresentations?.cityName
        // A failed lookup (offline, throttled) isn't remembered, so it's tried again.
        if name != nil {
            cache[key] = name
        }
        return name
    }
}
