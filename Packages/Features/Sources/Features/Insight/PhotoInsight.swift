import Foundation
import Geo
import Model
import Observation
import Photos
import Storage

/// One moment the scan thinks is worth keeping (#267), with everything it looked at.
struct InsightFinding: Identifiable, Equatable {
    enum Status: Equatable {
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
    /// How many times MapKit and the model were asked.
    private(set) var placeLookups = 0
    private(set) var modelCalls = 0
    private(set) var elapsed: Duration = .zero
    var days = 90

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
        let since = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now
        let sightings = await Self.sightings(since: since)
        // Newest first: the most recent findings show up while the rest are still being read.
        let moments = MomentGrouper.moments(from: sightings).reversed()
        total = moments.count
        phase = .looking
        var places = PlaceCache()
        for moment in moments {
            if stopRequested {
                break
            }
            await look(at: moment, places: &places)
            looked += 1
            elapsed = clock.now - started
        }
        elapsed = clock.now - started
        phase = .finished
    }

    private func look(at moment: PhotoMoment, places: inout PlaceCache) async {
        var evidence = MomentEvidence()
        var readAny = false
        for id in moment.samples() {
            guard let image = await PhotoReader.image(id: id) else { continue }
            readAny = true
            let read = await PhotoReader.read(image)
            evidence.labels.merge(read.labels) { max($0, $1) }
            evidence.text += read.text
        }
        guard readAny else {
            offPhone += 1
            return
        }
        let worthAsking = MomentClassifier.wantsPlaces(evidence)
        if worthAsking {
            if let cached = places[moment.centre] {
                evidence.places = cached
            } else {
                placeLookups += 1
                evidence.places = await NearbyPlaces.around(moment.centre)
                places[moment.centre] = evidence.places
                // MapKit limits how often an app may ask: stay well under it.
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
        let rules = MomentClassifier.guess(evidence)
        let asksModel = ModelJudge.isAvailable && (worthAsking || rules != nil)
        var model: MomentGuess?
        if asksModel {
            modelCalls += 1
            model = await ModelJudge.judge(evidence, at: moment.start)
        }
        guard rules != nil || model != nil else {
            nothing += 1
            return
        }
        findings.append(InsightFinding(moment: moment, evidence: evidence, rules: rules, model: model, modelAsked: asksModel))
    }

    /// Adds a finding as an entry on the day it happened, in the first collection of its kind:
    /// the thing is found by name or made. Ranked collections get it unranked, to place later.
    func add(_ finding: InsightFinding, named name: String, repository: Repository) throws {
        guard let guess = finding.verdict ?? finding.rules,
              let collection = try repository.collections().first(where: { $0.kind == guess.kind })
        else { return }
        let item = repository.upsertItem(named: name, externalRef: nil, in: collection)
        _ = repository.addEntry(to: item, date: finding.moment.start)
        try repository.save()
        setStatus(.added, of: finding)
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
        placeLookups = 0
        modelCalls = 0
        elapsed = .zero
        stopRequested = false
    }

    /// Photos taken since `date` that have a place, read with PhotoKit off the main thread.
    private static func sightings(since date: Date) async -> [PhotoSighting] {
        await Task.detached(priority: .utility) {
            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "creationDate >= %@", date as NSDate)
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
            let assets = PHAsset.fetchAssets(with: .image, options: options)
            var sightings: [PhotoSighting] = []
            assets.enumerateObjects { asset, _, _ in
                guard let created = asset.creationDate, let location = asset.location else { return }
                sightings.append(PhotoSighting(
                    id: asset.localIdentifier,
                    date: created,
                    point: GeoPoint(longitude: location.coordinate.longitude, latitude: location.coordinate.latitude),
                ))
            }
            return sightings
        }.value
    }
}

/// Places already looked up, by point rounded to about 50 m, so a café visited twice is asked
/// about once.
private struct PlaceCache {
    private var places: [String: [NearbyPlace]] = [:]

    subscript(point: GeoPoint) -> [NearbyPlace]? {
        get { places[Self.key(point)] }
        set { places[Self.key(point)] = newValue }
    }

    private static func key(_ point: GeoPoint) -> String {
        String(format: "%.4f,%.4f", point.latitude, point.longitude)
    }
}
