import Foundation
import Geo
import Model
import SwiftData

/// Which suggested visits have been dealt with, so a scan doesn't suggest them again (#65): a
/// visit added to the keepsakes or dismissed. Kept in the app's own settings, by the visit's id
/// (its first photo's), and never leaves the phone.
public struct VisitDecisions {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "photoVisits.handled") {
        self.defaults = defaults
        self.key = key
    }

    /// The ids of visits added or dismissed.
    public var handled: Set<String> {
        Set(defaults.stringArray(forKey: key) ?? [])
    }

    /// Remembers that `id` has been dealt with.
    public func markHandled(_ id: String) {
        defaults.set(Array(handled.union([id])).sorted(), forKey: key)
    }

    /// Countries the owner isn't interested in: trips there are never suggested (#276).
    public var ignoredCountries: Set<String> {
        Set(defaults.stringArray(forKey: ignoredKey) ?? [])
    }

    public func ignoreCountry(_ code: String) {
        defaults.set(Array(ignoredCountries.union([code.uppercased()])).sorted(), forKey: ignoredKey)
    }

    private var ignoredKey: String {
        key + ".ignoredCountries"
    }

    /// Forgets every decision, so dismissed visits are suggested again.
    public func reset() {
        defaults.removeObject(forKey: key)
        defaults.removeObject(forKey: ignoredKey)
    }
}

/// Why a visit found in your photos is, or isn't, offered as a trip (#309).
public enum VisitStanding: Sendable, Equatable {
    /// Offered in the Journal.
    case waiting
    /// That country already has something on those days: kept, or logged by hand.
    case alreadyKept
    /// Turned down (or kept before and since deleted).
    case dealtWith
    /// In a country you said never to suggest.
    case notInterested
    /// Where you lived at the time, near home.
    case atHome
    /// The photos weren't in any country (at sea, or no place).
    case atSea
}

public extension Repository {
    /// Why `visit` is or isn't offered (#309): the tests `pendingVisits` makes, in an order that
    /// says the most useful thing first. A trip merged from several visits is dealt with once all
    /// of them are.
    func standing(
        of visit: VisitCluster,
        handled: Set<String>,
        home: HomeHistory = HomeHistory(),
        homeBase: GeoPoint? = nil,
        ignoredCountries: Set<String> = [],
        calendar: Calendar = .current,
    ) -> VisitStanding {
        Self.standing(of: visit, by: VisitRules(
            handled: handled, home: home, homeBase: homeBase, ignoredCountries: ignoredCountries,
            entries: EntryDays(items: (try? context.fetch(FetchDescriptor<Item>())) ?? []), calendar: calendar,
        ))
    }

    /// The trips in `visits` with why each is or isn't offered (#309), earliest first: each visit's
    /// standing, then the visits with the same standing merged into trips (#276), then only trips
    /// of at least `VisitClusterer.minimumPhotos` photos. The Journal offers the waiting ones.
    func trips(
        from visits: [VisitCluster],
        handled: Set<String>,
        home: HomeHistory = HomeHistory(),
        homeBase: GeoPoint? = nil,
        ignoredCountries: Set<String> = [],
        calendar: Calendar = .current,
    ) -> [(trip: VisitCluster, standing: VisitStanding)] {
        let rules = VisitRules(
            handled: handled, home: home, homeBase: homeBase, ignoredCountries: ignoredCountries,
            entries: EntryDays(items: (try? context.fetch(FetchDescriptor<Item>())) ?? []), calendar: calendar,
        )
        let standings = Dictionary(grouping: visits) { Self.standing(of: $0, by: rules) }
        return standings
            .flatMap { standing, visits in
                TripMerger.merge(visits, calendar: calendar)
                    .filter { $0.photoCount >= VisitClusterer.minimumPhotos }
                    .map { (trip: $0, standing: standing) }
            }
            .sorted { $0.trip.start < $1.trip.start }
    }

    private static func standing(of visit: VisitCluster, by rules: VisitRules) -> VisitStanding {
        guard let code = visit.countryCode else { return .atSea }
        if rules.entries.has(country: code, from: visit.start, to: visit.end, calendar: rules.calendar) {
            return .alreadyKept
        }
        if visit.memberIDs.allSatisfy(rules.handled.contains) {
            return .dealtWith
        }
        if rules.ignoredCountries.contains(code) {
            return .notInterested
        }
        if rules.home.isHome(countryCode: code, on: visit.start) {
            // Home ground is never a trip; somewhere far from it, in the same country, is.
            guard let homeBase = rules.homeBase,
                  VisitClusterer.kilometres(from: visit.centre, to: homeBase) > HomeBase.awayKilometres
            else { return .atHome }
        }
        return .waiting
    }

    /// The trips worth suggesting, earliest first: visits not already dealt with, in a country
    /// (the only place a photo scan can name), not in one you're not interested in, not at home
    /// (the country you lived in at the time, #275, unless it's far from your home base, so a
    /// weekend in Edinburgh counts when you live in London, #277), and not already in the
    /// keepsakes (that country already has an entry within a day). Visits to the same country close
    /// together are merged into one trip (#276), whose `memberIDs` are all its visits.
    func pendingVisits(
        from visits: [VisitCluster],
        handled: Set<String>,
        home: HomeHistory = HomeHistory(),
        homeBase: GeoPoint? = nil,
        ignoredCountries: Set<String> = [],
        calendar: Calendar = .current,
    ) -> [VisitCluster] {
        trips(
            from: visits, handled: handled, home: home, homeBase: homeBase, ignoredCountries: ignoredCountries,
            calendar: calendar,
        )
        .filter { $0.standing == .waiting }
        .map(\.trip)
    }

    /// Whether `countryCode` is already stamped: it has an item in Countries with an entry. A new
    /// trip there is "another trip", and adds an entry rather than a new stamp (#276).
    func isStamped(countryCode: String) -> Bool {
        let items = (try? context.fetch(FetchDescriptor<Item>())) ?? []
        return items.contains { $0.countryCode?.uppercased() == countryCode.uppercased() && !($0.entries ?? []).isEmpty }
    }

    /// Adds a suggested visit to the keepsakes: the country is stamped in Countries (once, however
    /// many visits), with an entry on the day the visit started, and the visit becomes a trip of
    /// that country's name over its dates, holding that entry.
    ///
    /// - Returns: the visit's entry, or nil if the visit has no country, or there's no Countries
    ///   collection (nothing is added then).
    @discardableResult
    func acceptVisit(_ visit: VisitCluster, calendar: Calendar = .current) throws -> Entry? {
        guard
            let code = visit.countryCode,
            let country = CountryCatalog.shared.country(code: code),
            let countries = try collections(includeHidden: true).first(where: { $0.kind == .countries })
        else { return nil }
        let stamp = upsertItem(named: country.name, externalRef: "iso:\(country.code)", in: countries)
        stamp.countryCode = country.code
        let entry = (stamp.entries ?? []).first { calendar.isDate($0.date, inSameDayAs: visit.start) }
            ?? addEntry(to: stamp, date: visit.start)
        let trip = Trip(name: country.name, start: visit.start, end: max(visit.start, visit.end))
        context.insert(trip)
        entry.trip = trip
        try save()
        return entry
    }

    /// Adds the city a trip was in to the Cities drawer (#277): the city item (once, however many
    /// trips), at the trip's place, with an entry on the day the trip started, in the same `trip`
    /// as the country's entry.
    ///
    /// - Returns: the city's entry, or nil when `name` is empty or there's no Cities collection.
    @discardableResult
    func addCity(
        _ name: String,
        for visit: VisitCluster,
        in trip: Trip? = nil,
        stampsCountry: Bool = true,
        calendar: Calendar = .current,
    ) throws -> Entry? {
        try addCity(
            name, at: visit.centre, countryCode: visit.countryCode, on: visit.start, in: trip,
            stampsCountry: stampsCountry, calendar: calendar,
        )
    }

    /// A trip for a visit whose country isn't stamped (#315): one in the country you live in,
    /// named for its city when known.
    func tripWithoutStamp(for visit: VisitCluster, named city: String?) -> Trip {
        let name = city ?? visit.countryName ?? "A trip"
        let trip = Trip(name: name, start: visit.start, end: max(visit.start, visit.end))
        context.insert(trip)
        return trip
    }

    /// Adds the city at `point` to the Cities drawer, with an entry on `date` (#277, #309): for a
    /// trip, or for a café or film kept from your photos there. Its country is stamped too, as for
    /// any place, unless `stampsCountry` is false (the country you live in, #315).
    @discardableResult
    func addCity(
        _ name: String,
        at point: GeoPoint,
        countryCode: String?,
        on date: Date,
        in trip: Trip? = nil,
        stampsCountry: Bool = true,
        calendar: Calendar = .current,
    ) throws -> Entry? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              let cities = try collections(includeHidden: true).first(where: { $0.kind == .cities }) else { return nil }
        let code = countryCode?.uppercased() ?? ""
        let item = upsertItem(named: name, externalRef: "city:\(name.lowercased())|\(code)", in: cities)
        item.countryCode = countryCode
        if item.latitude == nil {
            item.latitude = point.latitude
            item.longitude = point.longitude
        }
        let entry = (item.entries ?? []).first { calendar.isDate($0.date, inSameDayAs: date) }
            ?? (stampsCountry ? addEntry(to: item, date: date) : unstampedEntry(for: item, on: date))
        entry.trip = trip ?? entry.trip
        try save()
        return entry
    }
}

extension Repository {
    /// An entry that doesn't stamp its item's country (`addEntry` does).
    private func unstampedEntry(for item: Item, on date: Date) -> Entry {
        let entry = Entry(date: date)
        context.insert(entry)
        entry.item = item
        return entry
    }
}

/// What decides whether a visit is offered (#309).
struct VisitRules {
    let handled: Set<String>
    let home: HomeHistory
    let homeBase: GeoPoint?
    let ignoredCountries: Set<String>
    let entries: EntryDays
    let calendar: Calendar
}

/// The days each country has an entry on, read once for a whole pass over the visits (#309):
/// a visit is already kept when its country has an entry from the day before it to the day after.
struct EntryDays {
    private let dates: [String: [Date]]

    init(items: [Item]) {
        var dates: [String: [Date]] = [:]
        for item in items {
            guard let code = item.countryCode?.uppercased() else { continue }
            dates[code, default: []] += (item.entries ?? []).map(\.date)
        }
        self.dates = dates
    }

    func has(country code: String, from start: Date, to end: Date, calendar: Calendar) -> Bool {
        guard
            let windowStart = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: start)),
            let windowEnd = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: end)),
            let days = dates[code.uppercased()]
        else { return false }
        return days.contains { $0 >= windowStart && $0 < windowEnd }
    }
}
