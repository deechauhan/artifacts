import Foundation
import Model

/// What kind of place a nearby point of interest is, as far as keepsakes care.
enum NearbyKind: String, Codable, Equatable, Sendable {
    case cafe
    case bakery
    case restaurant
    case bar
    case airport
    case cinema
    case other
}

/// A point of interest near a moment, from MapKit.
struct NearbyPlace: Codable, Equatable, Sendable {
    let name: String
    let kind: NearbyKind
    /// How far from the moment's centre, in metres.
    let metres: Double
}

/// Everything looked at for one moment (#267): what its photos show, any text in them, and
/// what's nearby. All found on the phone.
struct MomentEvidence: Codable, Equatable, Sendable {
    /// Vision's labels for the photos, with the highest confidence any photo gave each (0...1).
    var labels: [String: Double] = [:]
    /// Lines of text read from the photos.
    var text: [String] = []
    /// Points of interest near the moment, nearest first. Empty when none were looked up.
    var places: [NearbyPlace] = []

    /// The labels at or above `threshold`, most confident first.
    func labels(above threshold: Double) -> [(String, Double)] {
        labels.filter { $0.value >= threshold }.sorted { $0.value > $1.value }
    }
}

/// A guess at what a moment was: which kind of collection, and the thing's name when known.
struct MomentGuess: Codable, Equatable, Sendable {
    let kind: CollectionKind
    /// The café, restaurant, airline or film, when the evidence names it.
    let name: String?
    /// 0...1: how sure the rules (or the model) are.
    let confidence: Double
    /// Why, in plain words, for the Labs screen.
    let reasons: [String]
    /// Other nearby places it could be, most likely first (#336), to choose from before keeping.
    var alternatives: [String]?
}

extension MomentGuess {
    /// The model has the last word on *what* a moment was, even nothing. When it agrees with the
    /// rules on the kind, the rules' name stands if the model gave none: the rules only name what
    /// a catalogue or MapKit vouches for (a boarding pass's "BA" is British Airways), where the
    /// model's name must appear word for word in the evidence.
    static func combining(model: MomentGuess?, rules: MomentGuess?) -> MomentGuess? {
        guard let model else { return nil }
        guard let rules, rules.kind == model.kind else { return model }
        return MomentGuess(
            kind: model.kind,
            name: model.name ?? rules.name,
            confidence: max(model.confidence, rules.confidence),
            reasons: model.reasons,
            alternatives: model.alternatives,
        )
    }
}
