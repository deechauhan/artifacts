import Foundation
import Geo
import Model
import Observation
import Photos
import Storage

/// One memory found in your photos (#279): a trip (a country you visited) or a moment (a café,
/// restaurant, flight or film the photos show).
enum Memory: Identifiable, Equatable {
    case trip(VisitCluster)
    case moment(InsightFinding)

    var id: String {
        switch self {
        case let .trip(visit): "trip:\(visit.id)"
        case let .moment(finding): "moment:\(finding.id)"
        }
    }

    var date: Date {
        switch self {
        case let .trip(visit): visit.start
        case let .moment(finding): finding.moment.start
        }
    }

    /// Up to a few photos to show with it.
    var sampleIDs: [String] {
        switch self {
        case let .trip(visit): visit.sampleIDs
        case let .moment(finding): finding.moment.samples(3)
        }
    }
}

/// The memories queue: trips and moments, newest first, without the ones already kept or
/// turned down (#279).
enum MemoriesQueue {
    /// Newest first, except moments from photos you shared (#300), which come before everything,
    /// the latest share first.
    static func make(trips: [VisitCluster], moments: [InsightFinding], first shared: [String] = []) -> [Memory] {
        let found = trips.map(Memory.trip) + moments.filter { $0.verdict != nil && $0.status == .suggested }.map(Memory.moment)
        let order = Dictionary(shared.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: max)
        func rank(_ memory: Memory) -> Int? {
            if case let .moment(finding) = memory {
                return order[finding.id]
            }
            return nil
        }
        return found.sorted { first, second in
            switch (rank(first), rank(second)) {
            case let (.some(one), .some(two)): one > two
            case (.some, .none): true
            case (.none, .some): false
            case (.none, .none): first.date > second.date
            }
        }
    }
}

/// Memories from your photos, in the Journal (#279, #290): asks where you live, then looks through
/// the whole photo library, in the background and a bit at a time, and deals what it finds one at
/// a time, to keep or turn down. Everything is read on the phone.
@MainActor
@Observable
final class MemoriesModel {
    enum Phase: Equatable {
        /// Never asked for the photo library.
        case invite
        /// The photo library is off limits.
        case denied
        /// Allowed: scanning or caught up (see `scanner.phase`).
        case allowed
    }

    private(set) var phase: Phase
    private(set) var home = HomeStore().history
    /// Visits found in the country-level pass (where and when each photo was taken).
    private(set) var visits: [VisitCluster] = []
    /// The visits as trips worth offering: merged, away from home, not dealt with (#276, #277).
    private var offered: [VisitCluster] = []
    let scanner: MemoryScanner
    private let backfill = PhotoBackfill()

    /// The pass that reads where and when each photo was taken, for "Places in your photos".
    var tripScan: PhotoBackfill {
        backfill
    }

    /// Where you live, for leaving home out of what's kept (#315).
    var homeGround: MemoryPlaces.HomeGround {
        MemoryPlaces.HomeGround(history: home, base: home.current.flatMap { HomeBase.centre(of: visits, in: $0.countryCode) })
    }

    /// Every trip in your photos and why each is or isn't waiting in the Journal (#309): the same
    /// trips the Journal offers from.
    func trips(repository: Repository) -> [(trip: VisitCluster, standing: VisitStanding)] {
        _ = decisionsChanged
        let decisions = VisitDecisions()
        let base = home.current.flatMap { HomeBase.centre(of: visits, in: $0.countryCode) }
        return repository.trips(
            from: visits, handled: decisions.handled, home: home, homeBase: base, ignoredCountries: decisions.ignoredCountries,
        ) + keptSpanTrips.map { (trip: $0, standing: .alreadyKept) }
    }

    /// Bumped whenever a trip is kept or turned down, so views reading decisions (kept in
    /// UserDefaults, which isn't observed) read them again.
    private(set) var decisionsChanged = 0

    /// Runs of photos nothing places, not yet dealt with (#332).
    var unplacedSpans: [UnplacedSpan] {
        _ = decisionsChanged
        let handled = VisitDecisions().handled
        return backfill.unplacedSpans.filter { !handled.contains($0.id) }.sorted { $0.start > $1.start }
    }

    /// Keeps a run of photos without a place as a trip to `countryCode` (and `city`), once you've
    /// said (or confirmed) where it was (#332): stamped and kept with its photos like any trip.
    func addTrip(_ span: UnplacedSpan, in countryCode: String, city: String?, repository: Repository) {
        guard let country = CountryCatalog.shared.country(code: countryCode) else { return }
        // Where it was: your nearest photo in that country, else the country's middle.
        let near = [span.before, span.after].compactMap(\.self)
            .first { CountryCatalog.shared.country(at: $0.point)?.code == countryCode }
        let centre = near?.point ?? InkGlobeWorld.shared.country(code: countryCode)?.anchor.point
            ?? GeoPoint(longitude: 0, latitude: 0)
        let visit = VisitCluster(
            id: span.id, start: span.start, end: span.end, centre: centre, photoCount: span.count,
            sampleIDs: span.sampleIDs, countryCode: country.code, countryName: country.name,
        )
        keep(.trip(visit), city: city, repository: repository)
        KeptSpans().set(country.code, for: span.id)
    }

    /// The runs without a place you've said where they were, as trips there (#332).
    private var keptSpanTrips: [VisitCluster] {
        let kept = KeptSpans()
        return backfill.unplacedSpans.compactMap { span in
            guard let code = kept.country(for: span.id),
                  let country = CountryCatalog.shared.country(code: code) else { return nil }
            return VisitCluster(
                id: span.id, start: span.start, end: span.end,
                centre: InkGlobeWorld.shared.country(code: code)?.anchor.point ?? GeoPoint(longitude: 0, latitude: 0),
                photoCount: span.count, sampleIDs: span.sampleIDs, countryCode: code, countryName: country.name,
            )
        }
    }

    /// Adds a visit as a trip from "Places in your photos", whatever the Journal made of it: its
    /// country stamped, its city added, its photos kept (#309).
    func addTrip(_ visit: VisitCluster, repository: Repository) async {
        let city = await CityNamer.city(at: visit.centre)
        keep(.trip(visit), city: city, repository: repository)
    }

    init(scanner: MemoryScanner = .shared) {
        self.scanner = scanner
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .notDetermined: phase = .invite
        case .denied, .restricted: phase = .denied
        default: phase = .allowed
        }
    }

    var needsHome: Bool {
        home.current == nil
    }

    var queue: [Memory] {
        MemoriesQueue.make(trips: offered, moments: scanner.pending, first: scanner.shared)
    }

    var current: Memory? {
        queue.first
    }

    /// Works out which trips to offer: merged into trips, away from home (the home country counts
    /// when it's far from where most of your photos are), not dealt with, not ignored.
    private func refreshOffered(repository: Repository) {
        let decisions = VisitDecisions()
        let base = home.current.flatMap { HomeBase.centre(of: visits, in: $0.countryCode) }
        offered = repository.pendingVisits(
            from: visits, handled: decisions.handled, home: home, homeBase: base, ignoredCountries: decisions.ignoredCountries,
        )
    }

    func setHome(countryCode: String, repository: Repository) {
        var history = home
        history.setOnly(Home(countryCode: countryCode))
        HomeStore().history = history
        home = history
        refreshOffered(repository: repository)
    }

    /// Picks up a change to where you live made elsewhere (Settings, or Where you live from the
    /// photo-memories sheet), so trips at your new home aren't offered and old ones come back.
    func reloadHome(repository: Repository) {
        let stored = HomeStore().history
        guard stored != home else { return }
        home = stored
        refreshOffered(repository: repository)
    }

    /// Starts looking: asks for photo access if it hasn't been asked, then the trips (quick) and
    /// the whole library (long, in the background, resumable).
    func start(repository: Repository) {
        Task { @MainActor in
            await begin(repository: repository)
        }
    }

    /// Carries on where it left off, if it was allowed to and isn't done. Called when the Journal
    /// opens.
    func resumeIfNeeded(repository: Repository) async {
        guard phase == .allowed else { return }
        await begin(repository: repository)
    }

    private func begin(repository: Repository) async {
        if phase == .invite {
            let granted = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            phase = granted == .authorized || granted == .limited ? .allowed : .denied
        }
        guard phase == .allowed else { return }
        await scanner.placeKeptMemories(home: homeGround, repository: repository)
        async let found: Void = findTrips(repository: repository)
        if !scanner.isRunning, scanner.phase != .finished || scanner.state.finishedAt == nil || catchUpDue {
            await scanner.run()
        }
        await found
    }

    /// A finished scan looks again at new photos when the Journal opens, at most once an hour.
    private var catchUpDue: Bool {
        guard let finished = scanner.state.finishedAt else { return true }
        return Date.now.timeIntervalSince(finished) > 3600
    }

    private func findTrips(repository: Repository) async {
        // Already reading (the Journal opened twice): let that pass finish rather than restart it.
        guard backfill.phase != .scanning else { return }
        backfill.reset()
        await backfill.run()
        visits = backfill.visits
        refreshOffered(repository: repository)
    }

    /// Keeps the memory: a trip stamps its country (and adds its `city` to Cities, if known) with a
    /// trip of it; a moment becomes an entry for `name` in its collection.
    func keep(_ memory: Memory, named name: String? = nil, city: String? = nil, repository: Repository) {
        switch memory {
        case let .trip(visit):
            // A trip within the country you live in (far from home) is a trip, but the country
            // isn't stamped: you live there (#315).
            let inHomeCountry = homeGround.isHomeCountry(visit.countryCode, on: visit.start)
            let entry = inHomeCountry ? nil : try? repository.acceptVisit(visit)
            let trip = entry?.trip ?? (inHomeCountry ? repository.tripWithoutStamp(for: visit, named: city) : nil)
            let cityEntry = city.flatMap { try? repository.addCity($0, for: visit, in: trip, stampsCountry: !inHomeCountry) }
            markHandled(visit, repository: repository)
            // The photos go on the most specific entry: the city's, else the country's.
            if let target = cityEntry ?? entry {
                let ids = visit.sampleIDs
                Task { @MainActor in
                    await KeptPhotos.attach(ids: ids, to: target, repository: repository)
                }
            }
        case let .moment(finding):
            let trimmed = (name ?? finding.verdict?.name ?? "").trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return }
            scanner.keep(finding, named: trimmed, home: homeGround, repository: repository)
        }
    }

    /// Not interested in trips to this country: every suggestion for it goes, now and later (#276).
    func neverSuggest(countryOf visit: VisitCluster, repository: Repository) {
        guard let code = visit.countryCode else { return }
        VisitDecisions().ignoreCountry(code)
        refreshOffered(repository: repository)
    }

    /// Turns the memory down: it isn't offered again.
    func notThis(_ memory: Memory, repository: Repository) {
        switch memory {
        case let .trip(visit):
            markHandled(visit, repository: repository)
        case let .moment(finding):
            scanner.dismiss(finding)
        }
    }

    /// Every visit that went into a trip is dealt with, so none comes back as a trip of its own.
    private func markHandled(_ trip: VisitCluster, repository: Repository) {
        let decisions = VisitDecisions()
        for id in trip.memberIDs {
            decisions.markHandled(id)
        }
        decisionsChanged += 1
        refreshOffered(repository: repository)
    }

    /// Whether the photo-memories sheet has opened by itself, the first time (#297).
    static let introducedKey = "memories.introduced"

    /// Forgets the scan and every decision (Delete all data).
    static func reset() {
        UserDefaults.standard.removeObject(forKey: introducedKey)
        KeptSpans().reset()
        MemoryScanStore().erase()
        MemoryScanner.shared.forgetEverything()
    }
}
