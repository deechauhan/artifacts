import Foundation
import Geo

/// Looks at one moment (#267, #290): reads up to three of its photos, asks MapKit what's nearby
/// when that's worth it, makes the rules' guess, and asks Apple's model if it's there. The Labs
/// screen and the memories scan both use it.
struct MomentAnalyzer {
    /// What came of a moment.
    enum Outcome {
        case finding(InsightFinding)
        case nothing
        /// None of its photos could be read: not on the phone, no preview, and not downloadable
        /// now. Looked at again next time.
        case offPhone
    }

    struct Analysis {
        var outcome: Outcome
        var askedMaps = false
        var askedModel = false
        /// Read from iCloud (#306): a downloaded copy or the phone's preview.
        var fromICloud = false
    }

    private var places = PlaceCache()
    /// Whether photos kept only in iCloud may be downloaded to read (#306).
    var downloads = false
    /// Told what it's doing, step by step, to say so while it looks (#337).
    var report: (@MainActor @Sendable (ScanActivity) -> Void)?

    mutating func analyze(_ moment: PhotoMoment) async -> Analysis {
        let read = await read(moment)
        var evidence = read.evidence
        let fromICloud = read.fromICloud
        let readAny = read.readAny
        guard readAny else { return Analysis(outcome: .offPhone) }

        var result = Analysis(outcome: .nothing, fromICloud: fromICloud)
        let worthAsking = MomentClassifier.wantsPlaces(evidence)
        if worthAsking {
            if let cached = places[moment.centre] {
                evidence.places = cached
            } else {
                result.askedMaps = true
                await report?(.askingMaps)
                evidence.places = await NearbyPlaces.around(moment.centre)
                places[moment.centre] = evidence.places
                // MapKit limits how often an app may ask: stay well under it.
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
        let rules = MomentClassifier.guess(evidence)
        var model: MomentGuess?
        var modelAsked = false
        if worthAsking || rules != nil {
            if ModelJudge.isAvailable {
                await report?(.askingModel)
            }
            switch await ModelJudge.judge(evidence, at: moment.start) {
            case .unavailable, .failed:
                break
            case let .answered(guess):
                modelAsked = true
                model = guess
                result.askedModel = true
            }
        }
        guard rules != nil || model != nil else { return result }
        result.outcome = .finding(
            InsightFinding(moment: moment, evidence: evidence, rules: rules, model: model, modelAsked: modelAsked),
        )
        return result
    }

    /// What a few of the moment's photos show, and any text in them.
    private func read(_ moment: PhotoMoment) async -> Reading {
        var evidence = MomentEvidence()
        var readAny = false
        var fromICloud = false
        let samples = moment.samples()
        for (index, id) in samples.enumerated() {
            await report?(.reading(photo: index + 1, total: samples.count))
            let report = report
            let downloading: @Sendable () -> Void = {
                Task { @MainActor in report?(.downloading(photo: index + 1, total: samples.count)) }
            }
            // A photo is one picture; a video, a few frames of it (#299).
            for picture in await PhotoReader.pictures(id: id, download: downloads, onDownload: downloading) {
                readAny = true
                fromICloud = fromICloud || picture.source != .onPhone
                await report?(.readingText)
                let read = await PhotoReader.read(picture.image)
                evidence.labels.merge(read.labels) { max($0, $1) }
                evidence.text += read.text
            }
        }
        return Reading(evidence: evidence, readAny: readAny, fromICloud: fromICloud)
    }

    /// What reading a moment's photos came to.
    private struct Reading {
        let evidence: MomentEvidence
        let readAny: Bool
        let fromICloud: Bool
    }
}

/// Places already looked up, by point rounded to about 50 m, so a café visited twice is asked
/// about once.
struct PlaceCache {
    private var places: [String: [NearbyPlace]] = [:]

    subscript(point: GeoPoint) -> [NearbyPlace]? {
        get { places[Self.key(point)] }
        set { places[Self.key(point)] = newValue }
    }

    private static func key(_ point: GeoPoint) -> String {
        String(format: "%.4f,%.4f", point.latitude, point.longitude)
    }
}

/// What the scan is doing right now (#337), said under its progress so a slow moment isn't a
/// mystery: reading photos, downloading from iCloud, reading what's in them, asking Apple Maps or
/// Apple Intelligence.
enum ScanActivity: Equatable, Sendable {
    case reading(photo: Int, total: Int)
    case downloading(photo: Int, total: Int)
    case readingText
    case askingMaps
    case askingModel

    var words: String {
        switch self {
        case let .reading(photo, total): "Reading photo \(photo) of \(total)"
        case let .downloading(photo, total): "Downloading photo \(photo) of \(total) from iCloud"
        case .readingText: "Reading what's in it, and any text"
        case .askingMaps: "Asking Apple Maps what was nearby"
        case .askingModel: "Checking with Apple Intelligence"
        }
    }
}
