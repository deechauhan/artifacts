import CoreLocation
import DesignSystem
import Foundation
import Geo
import Model
import simd
import SwiftUI

/// A trip drawn on the Atlas (#321): its places joined in the order you went, as a dotted line
/// in the trip's own ink.
struct AtlasRoute: Identifiable, Equatable {
    let id: UUID
    let name: String
    let stops: [GeoPoint]
    let ink: Color

    static func == (lhs: AtlasRoute, rhs: AtlasRoute) -> Bool {
        lhs.id == rhs.id && lhs.stops == rhs.stops
    }

    var coordinates: [CLLocationCoordinate2D] {
        stops.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    }
}

extension AtlasLogic {
    /// Whether routes are drawn (the style menu's switch), remembered.
    static let routesKey = "atlas.routes"

    /// Every trip with two or more places that have a position, its stops in the order of its
    /// entries (one stop for entries in a row at the same place), with an ink of its own.
    /// With a filter on, only the trip's entries that pass it count.
    static func routes(trips: [Trip], filter: AtlasFilter = AtlasFilter()) -> [AtlasRoute] {
        trips.compactMap { trip -> AtlasRoute? in
            let entries = (trip.entries ?? [])
                .filter { !filter.isActive || filter.matches($0) }
                .sorted { $0.date < $1.date }
            var stops: [GeoPoint] = []
            for entry in entries {
                guard let latitude = entry.item?.latitude, let longitude = entry.item?.longitude else { continue }
                let stop = GeoPoint(longitude: longitude, latitude: latitude)
                if stops.last != stop {
                    stops.append(stop)
                }
            }
            guard stops.count >= 2 else { return nil }
            return AtlasRoute(id: trip.id, name: trip.name, stops: stops, ink: AtlasTheme.popInk(for: trip.id.uuidString))
        }
    }

    /// Points along the great circle from `start` to `end`, so a long leg curves on the globe as
    /// a flight would rather than cutting through it.
    static func greatCircle(from start: GeoPoint, to end: GeoPoint, steps: Int = 24) -> [GeoPoint] {
        let first = GlobeSphere.vector(start)
        let last = GlobeSphere.vector(end)
        let angle = acos(min(max(simd_dot(first, last), -1), 1))
        guard angle > 1e-6 else { return [start, end] }
        return (0 ... steps).map { step in
            let fraction = Double(step) / Double(steps)
            let point = (sin((1 - fraction) * angle) * first + sin(fraction * angle) * last) / sin(angle)
            return GlobeSphere.point(point)
        }
    }
}
