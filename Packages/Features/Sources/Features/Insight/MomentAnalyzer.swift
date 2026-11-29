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

    mutating func analyze(_ moment: PhotoMoment) async -> Analysis {
        var evidence = MomentEvidence()
        var readAny = false
        var fromICloud = false
        for id in moment.samples() {
            // A photo is one picture; a video, a few frames of it (#299).
            for picture in await PhotoReader.pictures(id: id, download: downloads) {
                readAny = true
                fromICloud = fromICloud || picture.source != .onPhone
                let read = await PhotoReader.read(picture.image)
                evidence.labels.merge(read.labels) { max($0, $1) }
                evidence.text += read.text
            }
        }
        guard readAny else { return Analysis(outcome: .offPhone) }

        var result = Analysis(outcome: .nothing, fromICloud: fromICloud)
        let worthAsking = MomentClassifier.wantsPlaces(evidence)
        if worthAsking {
            if let cached = places[moment.centre] {
                evidence.places = cached
            } else {
                result.askedMaps = true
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
