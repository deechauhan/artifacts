import Foundation

/// Somewhere you've lived (#275): a country, perhaps a city, and when you moved there.
public struct Home: Codable, Equatable, Hashable, Sendable {
    /// ISO 3166-1 alpha-2, e.g. "GB".
    public var countryCode: String
    /// The city, when you've said; nil means the whole country is home.
    public var city: String?
    /// When you moved there; nil for the first home you gave, which counts from always.
    public var since: Date?

    public init(countryCode: String, city: String? = nil, since: Date? = nil) {
        self.countryCode = countryCode.uppercased()
        self.city = city
        self.since = since
    }
}

/// Where you've lived, oldest first (#275). Photo suggestions never offer your home country as a
/// trip while it was home, and moving is just a new home from a date: photos from before the
/// move are judged against the home you had then.
public struct HomeHistory: Codable, Equatable, Sendable {
    public private(set) var homes: [Home]

    public init(_ homes: [Home] = []) {
        self.homes = Self.ordered(homes)
    }

    /// The home now, if one has been given.
    public var current: Home? {
        homes.last
    }

    /// The home on `date`: the latest home moved into by then (a home with no date counts from
    /// always). Before the first dated move with no undated home, nil.
    public func home(on date: Date) -> Home? {
        homes.last { ($0.since ?? .distantPast) <= date }
    }

    /// Whether `countryCode` was home on `date`.
    public func isHome(countryCode: String, on date: Date) -> Bool {
        home(on: date)?.countryCode == countryCode.uppercased()
    }

    /// Sets where you live with no history: the first answer, or a correction of it.
    public mutating func setOnly(_ home: Home) {
        homes = [Home(countryCode: home.countryCode, city: home.city, since: nil)]
    }

    /// You moved to `home` on its `since` date; homes moved into on or after that date are
    /// replaced by it.
    public mutating func moved(to home: Home) {
        guard let since = home.since else {
            setOnly(home)
            return
        }
        homes = Self.ordered(homes.filter { ($0.since ?? .distantPast) < since } + [home])
    }

    /// Forgets one home (a move entered by mistake).
    public mutating func remove(_ home: Home) {
        homes.removeAll { $0 == home }
    }

    private static func ordered(_ homes: [Home]) -> [Home] {
        homes.sorted { ($0.since ?? .distantPast) < ($1.since ?? .distantPast) }
    }

    /// The country most photos were taken in, by the number of days photographed there: a
    /// guess at home, to ask about, never to assume.
    public static func likelyHome(from visits: [VisitCluster], calendar: Calendar = .current) -> String? {
        var days: [String: Int] = [:]
        for visit in visits {
            guard let code = visit.countryCode else { continue }
            let span = calendar.dateComponents([.day], from: calendar.startOfDay(for: visit.start), to: visit.end).day ?? 0
            days[code, default: 0] += span + 1
        }
        return days.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key
    }
}

/// Where the home history is kept: the app's own settings, on this phone (#275).
public struct HomeStore {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "home.history") {
        self.defaults = defaults
        self.key = key
    }

    public var history: HomeHistory {
        get {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(HomeHistory.self, from: $0) } ?? HomeHistory()
        }
        nonmutating set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: key)
        }
    }

    /// Forgets where you live (Delete all data).
    public func reset() {
        defaults.removeObject(forKey: key)
    }
}
