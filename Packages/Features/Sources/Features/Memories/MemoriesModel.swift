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
    static func make(
        trips: [VisitCluster],
        moments: [InsightFinding],
        handledMoments: Set<String>,
    ) -> [Memory] {
        let found = trips.map(Memory.trip)
            + moments.filter { $0.verdict != nil && !handledMoments.contains($0.id) }.map(Memory.moment)
        return found.sorted { $0.date > $1.date }
    }
}

/// Memories from your photos, in the Journal (#279): asks where you live, then looks through the
/// photo library (when the Journal opens, at most once an hour) and deals what it finds one at a
/// time, to keep or turn down. Everything is read on the phone.
@MainActor
@Observable
final class MemoriesModel {
    enum Phase: Equatable {
        /// Never asked for the photo library.
        case invite
        /// The photo library is off limits.
        case denied
        case looking
        case ready
    }

    private(set) var phase: Phase
    private(set) var queue: [Memory] = []
    private(set) var home = HomeStore().history

    private let backfill = PhotoBackfill()
    private let insight = PhotoInsight()
    private let defaults: UserDefaults
    /// How far back moments (cafés, films…) are looked for: Vision reads each photo, so the
    /// Journal keeps it to recent ones; Settings can look further back.
    static let momentDays = 30
    static let lastLookKey = "memories.lastLook"
    static let momentsKey = "memories.moments.handled"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .notDetermined: phase = .invite
        case .denied, .restricted: phase = .denied
        default: phase = .ready
        }
    }

    var needsHome: Bool {
        home.current == nil
    }

    var current: Memory? {
        queue.first
    }

    func setHome(countryCode: String) {
        var history = home
        history.setOnly(Home(countryCode: countryCode))
        HomeStore().history = history
        home = history
        queue.removeAll { memory in
            guard case let .trip(visit) = memory, let code = visit.countryCode else { return false }
            return history.isHome(countryCode: code, on: visit.start)
        }
    }

    /// Looks through the photos if it hasn't today (or `force`), asking for access first.
    func lookIfDue(repository: Repository, force: Bool = false) async {
        guard phase != .looking, phase != .denied else { return }
        if !force {
            // Only once allowed; not while there's still something to go through; and not more
            // than once an hour (the queue isn't kept, so a fresh launch looks again).
            guard phase != .invite, queue.isEmpty else { return }
            if let last = defaults.object(forKey: Self.lastLookKey) as? Date, Date.now.timeIntervalSince(last) < 3600 {
                return
            }
        }
        phase = .looking
        backfill.reset()
        await backfill.run()
        guard backfill.access.canRead else {
            phase = .denied
            return
        }
        insight.days = Self.momentDays
        await insight.run()
        defaults.set(Date.now, forKey: Self.lastLookKey)
        let trips = repository.pendingVisits(from: backfill.visits, handled: VisitDecisions().handled, home: home)
        queue = MemoriesQueue.make(trips: trips, moments: insight.findings, handledMoments: handledMoments)
        phase = .ready
    }

    /// Keeps the memory: a trip stamps its country with a trip of it; a moment becomes an entry
    /// for `name` in its collection.
    func keep(_ memory: Memory, named name: String? = nil, repository: Repository) {
        switch memory {
        case let .trip(visit):
            _ = try? repository.acceptVisit(visit)
            VisitDecisions().markHandled(visit.id)
        case let .moment(finding):
            let trimmed = (name ?? finding.verdict?.name ?? "").trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return }
            try? insight.add(finding, named: trimmed, repository: repository)
            markHandled(finding)
        }
        queue.removeAll { $0.id == memory.id }
    }

    /// Turns the memory down: it isn't offered again.
    func notThis(_ memory: Memory) {
        switch memory {
        case let .trip(visit): VisitDecisions().markHandled(visit.id)
        case let .moment(finding): markHandled(finding)
        }
        queue.removeAll { $0.id == memory.id }
    }

    private var handledMoments: Set<String> {
        Set(defaults.stringArray(forKey: Self.momentsKey) ?? [])
    }

    private func markHandled(_ finding: InsightFinding) {
        defaults.set(Array(handledMoments.union([finding.id])).sorted(), forKey: Self.momentsKey)
    }

    /// Forgets every decision and when it last looked (Delete all data).
    static func reset(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: lastLookKey)
        defaults.removeObject(forKey: momentsKey)
    }
}
