import Foundation
import Geo
import Model
import Observation
import Photos
import Storage

/// One moment the scan thinks is worth keeping (#267), with everything it looked at.
struct InsightFinding: Identifiable, Equatable, Codable {
    enum Status: String, Codable, Equatable {
        case suggested
        case added
        case dismissed
    }

    var id: String {
        moment.id
    }

    let moment: PhotoMoment
    let evidence: MomentEvidence
    /// What the rules made of it.
    let rules: MomentGuess?
    /// What Apple's model made of it: nil if it said nothing, or wasn't asked.
    let model: MomentGuess?
    /// Whether the model was asked at all.
    let modelAsked: Bool
    var status = Status.suggested
    /// The name it was kept under (#309); nil for memories kept before that, until they're placed.
    var keptAs: String?

    /// The model's answer when it was asked (it can overrule the rules, even to nothing), else the
    /// rules'.
    var verdict: MomentGuess? {
        modelAsked ? MomentGuess.combining(model: model, rules: rules) : rules
    }
}

/// Looks through recent photos for cafés, restaurants, flights and films (#267): groups them into
/// moments, reads what each shows, looks up what's nearby when that's worth it, and guesses. A
/// spike: it keeps every finding, including those the model turned down, so the Labs screen can
/// show how the rules and the model compare.
@MainActor
@Observable
final class PhotoInsight {
    enum Phase: Equatable {
        case idle
        case denied
        case reading
        case looking
        case finished
    }

    private(set) var phase = Phase.idle
    private(set) var findings: [InsightFinding] = []
    /// Moments looked at so far, and how many there are.
    private(set) var looked = 0
    private(set) var total = 0
    /// Moments with nothing to keep.
    private(set) var nothing = 0
    /// Moments none of whose photos were on the phone (only in iCloud).
    private(set) var offPhone = 0
    /// Moments read from iCloud: downloaded, or from the phone's preview (#306).
    private(set) var fromICloud = 0
    /// What it's doing right now (#337).
    private(set) var activity: ScanActivity?
    /// How many times MapKit and the model were asked.
    private(set) var placeLookups = 0
    private(set) var modelCalls = 0
    private(set) var elapsed: Duration = .zero
    /// How far back to look, in days; `everything` looks through the whole library.
    var days = 90
    static let everything = 0

    /// Where to start reading: `days` ago, or nil for the whole library.
    var since: Date? {
        days == Self.everything ? nil : Calendar.current.date(byAdding: .day, value: -days, to: .now)
    }

    private var stopRequested = false

    var progress: Double {
        total > 0 ? Double(looked) / Double(total) : 0
    }

    func stop() {
        stopRequested = true
    }

    func run() async {
        guard phase != .reading, phase != .looking else { return }
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        guard status == .authorized || status == .limited else {
            phase = .denied
            return
        }
        reset()
        let clock = ContinuousClock()
        let started = clock.now
        phase = .reading
        let sightings = await Self.sightings(since: since)
        // Newest first: the most recent findings show up while the rest are still being read.
        let moments = MomentGrouper.moments(from: sightings).reversed()
        total = moments.count
        phase = .looking
        var analyzer = MomentAnalyzer()
        analyzer.downloads = await CloudPhotos.mayDownload()
        analyzer.report = { [weak self] activity in self?.activity = activity }
        defer { activity = nil }
        for moment in moments {
            if stopRequested {
                break
            }
            await look(at: moment, analyzer: &analyzer)
            looked += 1
            elapsed = clock.now - started
        }
        elapsed = clock.now - started
        phase = .finished
    }

    private func look(at moment: PhotoMoment, analyzer: inout MomentAnalyzer) async {
        let analysis = await analyzer.analyze(moment)
        if analysis.askedMaps {
            placeLookups += 1
        }
        if analysis.askedModel {
            modelCalls += 1
        }
        if analysis.fromICloud {
            fromICloud += 1
        }
        switch analysis.outcome {
        case .offPhone: offPhone += 1
        case .nothing: nothing += 1
        case let .finding(finding): findings.append(finding)
        }
    }

    /// Adds a finding as an entry on the day it happened, in the first collection of its kind:
    /// the thing is found by name or made. Ranked collections get it unranked, to place later.
    func add(_ finding: InsightFinding, named name: String, repository: Repository) throws {
        guard let guess = finding.verdict ?? finding.rules,
              let collection = try repository.collections().first(where: { $0.kind == guess.kind })
        else { return }
        let item = repository.upsertItem(named: name, externalRef: nil, in: collection)
        let entry = repository.addEntry(to: item, date: finding.moment.start)
        try repository.save()
        setStatus(.added, of: finding)
        let ids = finding.moment.samples(KeptPhotos.limit)
        Task { @MainActor in
            await KeptPhotos.attach(ids: ids, to: entry, repository: repository)
        }
    }

    func dismiss(_ finding: InsightFinding) {
        setStatus(.dismissed, of: finding)
    }

    private func setStatus(_ status: InsightFinding.Status, of finding: InsightFinding) {
        guard let index = findings.firstIndex(where: { $0.id == finding.id }) else { return }
        findings[index].status = status
    }

    private func reset() {
        findings = []
        looked = 0
        total = 0
        nothing = 0
        offPhone = 0
        fromICloud = 0
        placeLookups = 0
        modelCalls = 0
        elapsed = .zero
        stopRequested = false
    }

    /// Photos and videos (#299) taken since `date` that have a place, read with PhotoKit off the
    /// main thread. `since` nil reads the whole library.
    static func sightings(since date: Date?) async -> [PhotoSighting] {
        await Task.detached(priority: .utility) {
            let assets = LibraryAssets.fetch(since: date)
            var sightings: [PhotoSighting] = []
            var unplaced: [UnplacedPhoto] = []
            assets.enumerateObjects { asset, _, _ in
                guard let created = asset.creationDate else { return }
                guard let location = asset.location else {
                    unplaced.append(UnplacedPhoto(id: asset.localIdentifier, date: created))
                    return
                }
                sightings.append(PhotoSighting(
                    id: asset.localIdentifier,
                    date: created,
                    point: GeoPoint(longitude: location.coordinate.longitude, latitude: location.coordinate.latitude),
                ))
            }
            // A camera's photos without a place take the place of a phone photo near them (#332).
            return sightings + PlaceInference.infer(placed: sightings, unplaced: unplaced).sightings
        }.value
    }
}
