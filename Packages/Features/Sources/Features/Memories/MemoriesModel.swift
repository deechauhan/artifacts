import Foundation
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
    static func make(trips: [VisitCluster], moments: [InsightFinding]) -> [Memory] {
        let found = trips.map(Memory.trip) + moments.filter { $0.verdict != nil && $0.status == .suggested }.map(Memory.moment)
        return found.sorted { $0.date > $1.date }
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
    /// Trips found in the country-level pass (where and when each photo was taken).
    private var trips: [VisitCluster] = []
    let scanner: MemoryScanner
    private let backfill = PhotoBackfill()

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
        MemoriesQueue.make(trips: tripsToOffer, moments: scanner.pending)
    }

    var current: Memory? {
        queue.first
    }

    /// Trips not already dealt with, and never to the country you lived in at the time.
    private var tripsToOffer: [VisitCluster] {
        let decisions = VisitDecisions()
        let handled = decisions.handled
        let ignored = decisions.ignoredCountries
        return trips.filter { visit in
            guard !handled.contains(visit.id), let code = visit.countryCode, !ignored.contains(code) else { return false }
            return !home.isHome(countryCode: code, on: visit.start)
        }
    }

    func setHome(countryCode: String) {
        var history = home
        history.setOnly(Home(countryCode: countryCode))
        HomeStore().history = history
        home = history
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

    private func findTrips(repository _: Repository) async {
        backfill.reset()
        await backfill.run()
        trips = backfill.visits
    }

    /// Keeps the memory: a trip stamps its country with a trip of it; a moment becomes an entry
    /// for `name` in its collection.
    func keep(_ memory: Memory, named name: String? = nil, repository: Repository) {
        switch memory {
        case let .trip(visit):
            let entry = try? repository.acceptVisit(visit)
            VisitDecisions().markHandled(visit.id)
            trips.removeAll { $0.id == visit.id }
            if let entry {
                let ids = visit.sampleIDs
                Task { @MainActor in
                    await KeptPhotos.attach(ids: ids, to: entry, repository: repository)
                }
            }
        case let .moment(finding):
            let trimmed = (name ?? finding.verdict?.name ?? "").trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return }
            scanner.keep(finding, named: trimmed, repository: repository)
        }
    }

    /// Not interested in trips to this country: every suggestion for it goes, now and later (#276).
    func neverSuggest(countryOf visit: VisitCluster) {
        guard let code = visit.countryCode else { return }
        VisitDecisions().ignoreCountry(code)
        trips.removeAll { $0.countryCode == code }
    }

    /// Turns the memory down: it isn't offered again.
    func notThis(_ memory: Memory) {
        switch memory {
        case let .trip(visit):
            VisitDecisions().markHandled(visit.id)
            trips.removeAll { $0.id == visit.id }
        case let .moment(finding):
            scanner.dismiss(finding)
        }
    }

    /// Forgets the scan and every decision (Delete all data).
    static func reset() {
        MemoryScanStore().erase()
        MemoryScanner.shared.forgetEverything()
    }
}
