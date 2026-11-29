import CoreLocation
import DesignSystem
import Foundation
import Geo
import MapKit
import Model
import SwiftUI

/// One place to pin on the Atlas (#307): a café, restaurant, cinema… with a position, tinted by
/// its collection. Countries are ink, not pins.
struct AtlasPlace: Identifiable, Equatable {
    let id: UUID
    let name: String
    let point: GeoPoint
    let collection: String
    let symbol: String
    let ink: Color
}

/// Places that sit close together on the map at this zoom, drawn as one numbered bubble.
struct AtlasCluster: Identifiable, Equatable {
    let id: String
    let places: [AtlasPlace]
    /// Their middle.
    let latitude: Double
    let longitude: Double

    var isSingle: Bool {
        places.count == 1
    }

    /// The ink most of them share, for the bubble.
    var ink: Color {
        let counts = Dictionary(grouping: places, by: \.collection)
        let commonest = counts.max { $0.value.count < $1.value.count }
        return commonest?.value.first?.ink ?? Palette.brand.color
    }

    /// The region that shows all of them, with some room round the edge.
    var region: MKCoordinateRegion {
        let latitudes = places.map(\.point.latitude)
        let longitudes = places.map(\.point.longitude)
        let span = max(
            (latitudes.max() ?? 0) - (latitudes.min() ?? 0),
            (longitudes.max() ?? 0) - (longitudes.min() ?? 0),
        )
        let padded = max(span * 1.6, 0.02)
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            span: MKCoordinateSpan(latitudeDelta: padded, longitudeDelta: padded),
        )
    }
}

extension AtlasLogic {
    /// Every place to pin (#307): items with a position and an entry (one passing `filter` when
    /// it's on), outside the Countries drawer.
    static func places(items: [Item], filter: AtlasFilter = AtlasFilter()) -> [AtlasPlace] {
        items.compactMap { item -> AtlasPlace? in
            guard
                item.collection?.kind != .countries,
                let latitude = item.latitude, let longitude = item.longitude,
                hasEntry(item, passing: filter)
            else { return nil }
            return AtlasPlace(
                id: item.id,
                name: item.name,
                point: GeoPoint(longitude: longitude, latitude: latitude),
                collection: item.collection?.name ?? "",
                symbol: item.collection?.icon ?? "mappin",
                ink: item.collection?.accent.token.color ?? Palette.brand.color,
            )
        }
    }

    /// How many cells across the view places are grouped into.
    static let clusterCells = 7.0

    /// The places in `region` grouped by where they fall on a grid fixed to the world (so a
    /// cluster doesn't jump about as the map pans), about a seventh of the view across. Zoomed
    /// in far enough, every place stands alone.
    static func clusters(_ places: [AtlasPlace], in region: AtlasRegion, cells: Double = clusterCells) -> [AtlasCluster] {
        let cellLatitude = max(region.latitudeSpan / cells, 1e-6)
        let cellLongitude = max(region.longitudeSpan / cells, 1e-6)
        let inView = places.filter { region.contains(latitude: $0.point.latitude, longitude: $0.point.longitude) }
        let groups = Dictionary(grouping: inView) { place in
            let row = Int((place.point.latitude / cellLatitude).rounded(.down))
            let column = Int((place.point.longitude / cellLongitude).rounded(.down))
            return "\(row),\(column)"
        }
        let cells = groups.map { key, places in
            AtlasCluster(
                id: places.count == 1 ? places[0].id.uuidString : "cluster-\(key)-\(places.count)",
                places: places.sorted { $0.name < $1.name },
                latitude: places.map(\.point.latitude).reduce(0, +) / Double(places.count),
                longitude: places.map(\.point.longitude).reduce(0, +) / Double(places.count),
            )
        }
        return merged(cells, closerThan: cellLatitude * 0.9, cellLongitude * 0.9).sorted { $0.id < $1.id }
    }

    /// Neighbouring cells' bubbles can sit on top of each other: the biggest first, each takes in
    /// any bubble closer to it than about a cell.
    private static func merged(_ clusters: [AtlasCluster], closerThan latitude: Double, _ longitude: Double) -> [AtlasCluster] {
        var kept: [AtlasCluster] = []
        for cluster in clusters
            .sorted(by: { $0.places.count > $1.places.count || ($0.places.count == $1.places.count && $0.id < $1.id) })
        {
            if let index = kept.firstIndex(where: {
                abs($0.latitude - cluster.latitude) < latitude && abs($0.longitude - cluster.longitude) < longitude
            }) {
                let places = (kept[index].places + cluster.places).sorted { $0.name < $1.name }
                kept[index] = AtlasCluster(
                    id: kept[index].id.hasPrefix("cluster-") ? kept[index].id : "cluster-\(kept[index].id)",
                    places: places,
                    latitude: places.map(\.point.latitude).reduce(0, +) / Double(places.count),
                    longitude: places.map(\.point.longitude).reduce(0, +) / Double(places.count),
                )
            } else {
                kept.append(cluster)
            }
        }
        return kept
    }
}
