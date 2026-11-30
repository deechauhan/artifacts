import CoreLocation
import DesignSystem
import Foundation
import Geo
import MapKit
import Model

/// What the Atlas shows and says, kept apart from the views so it's unit-tested (#49).
enum AtlasLogic {
    /// The countries you've been to: the ones stamped in the Countries collection (a café in
    /// Lisbon stamps Portugal there, so this covers every place you've logged).
    static func visitedCodes(items: [Item]) -> Set<String> {
        Set(items.filter { $0.collection?.kind == .countries }.compactMap { $0.countryCode?.uppercased() })
    }

    /// The countries to ink: the stamped ones, or with a filter on, the countries the matching
    /// entries were made in.
    static func inkedCodes(items: [Item], entries: [Entry], filter: AtlasFilter) -> Set<String> {
        guard filter.isActive else { return visitedCodes(items: items) }
        return Set(filter.apply(to: entries).compactMap { $0.item?.countryCode?.uppercased() })
    }

    /// The years there are entries in, newest first, for the filter's year pickers.
    static func years(of entries: [Entry], calendar: Calendar = .current) -> [Int] {
        Array(Set(entries.map { calendar.component(.year, from: $0.date) })).sorted(by: >)
    }

    /// Every entry made in `code`, newest first: the country's own stamp and the cafés, films
    /// and so on logged there.
    static func entries(inCountry code: String, from entries: [Entry]) -> [Entry] {
        entries
            .filter { $0.item?.countryCode?.uppercased() == code.uppercased() }
            .sorted { $0.date > $1.date }
    }

    /// The line over the map: how much of the world is inked, or a ghost line before the first
    /// stamp (never a bare "0").
    static func headline(
        visited count: Int,
        isFiltered: Bool = false,
        through label: String? = nil,
        worldTotal: Int = DrawerSummary.worldCountries,
    ) -> String {
        if let label {
            // Through time (#320, #338): where you'd been by then.
            guard count > 0 else { return "By \(label): nowhere yet" }
            return "By \(label): \(PassportSpreadCard.title(count: count, worldTotal: worldTotal))"
        }
        guard count > 0 else {
            return isFiltered ? "Nothing matches these filters" : "Your countries will fill with ink here"
        }
        return PassportSpreadCard.title(count: count, worldTotal: worldTotal)
    }

    /// The country's outlines as map coordinates, one array per ring. Built fresh each time:
    /// the map reads them through `AtlasRingCache`, which keeps what it has built.
    static func rings(of country: Country) -> [[CLLocationCoordinate2D]] {
        country.outlines
            .filter { $0.count > 2 }
            .map { ring in ring.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) } }
    }

    /// The country under a tap on the map, or nil over the open sea.
    static func country(at coordinate: CLLocationCoordinate2D, in catalog: CountryCatalog = .shared) -> Country? {
        catalog.country(at: GeoPoint(longitude: coordinate.longitude, latitude: coordinate.latitude))
    }

    // MARK: - Pins

    /// Whether `item` has an entry, one that passes `filter` when it's on.
    static func hasEntry(_ item: Item, passing filter: AtlasFilter) -> Bool {
        let entries = item.entries ?? []
        return filter.isActive ? entries.contains { filter.matches($0) } : !entries.isEmpty
    }

    /// "Savoured 3 times, last 12 Nov 2026" / "Savoured once, 4 Mar 2026" / a ghost line.
    static func visitLine(entryDates: [Date]) -> String {
        guard let last = entryDates.max() else { return "Nothing savoured here yet." }
        let when = last.formatted(date: .abbreviated, time: .omitted)
        return entryDates.count == 1 ? "Savoured once, \(when)" : "Savoured \(entryDates.count) times, last \(when)"
    }

    /// "3 entries" / "1 entry".
    static func entryCount(_ count: Int) -> String {
        count == 1 ? "1 entry" : "\(count) entries"
    }

    /// What the sheet says when a country has nothing in it yet.
    static func emptyLine(for country: Country, isVisited: Bool) -> String {
        isVisited
            ? "Stamped, with nothing savoured in \(country.name) yet."
            : "Not stamped yet. Savour something in \(country.name), or stamp it from the Countries drawer."
    }
}

/// The part of the world the map is showing: a middle and how far it spans each way.
struct AtlasRegion: Equatable {
    let centreLatitude: Double
    let centreLongitude: Double
    let latitudeSpan: Double
    let longitudeSpan: Double

    /// Whether a place is inside, wrapping round the antimeridian.
    func contains(latitude: Double, longitude: Double) -> Bool {
        abs(latitude - centreLatitude) <= latitudeSpan / 2 && abs(offset(longitude)) <= longitudeSpan / 2
    }

    /// Degrees from the middle, for ordering (longitude shrinks towards the poles).
    func distance(latitude: Double, longitude: Double) -> Double {
        let across = offset(longitude) * cos(centreLatitude * .pi / 180)
        return hypot(latitude - centreLatitude, across)
    }

    /// The signed longitude gap to the middle, the short way round.
    private func offset(_ longitude: Double) -> Double {
        var gap = (longitude - centreLongitude).truncatingRemainder(dividingBy: 360)
        if gap > 180 {
            gap -= 360
        } else if gap < -180 {
            gap += 360
        }
        return gap
    }
}

extension AtlasRegion {
    /// The region a map camera shows.
    init(_ region: MKCoordinateRegion) {
        self.init(
            centreLatitude: region.center.latitude,
            centreLongitude: region.center.longitude,
            latitudeSpan: region.span.latitudeDelta,
            longitudeSpan: region.span.longitudeDelta,
        )
    }
}
