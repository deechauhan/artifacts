import Foundation
import FoundationModels
import Model

/// Asks Apple's on-device language model to weigh a moment's evidence (#267). It's given text
/// only (labels, words read from the photos, nearby places, the time), never a picture, and it
/// runs on the phone: nothing is sent anywhere. Only on devices with Apple Intelligence turned on;
/// elsewhere the rules decide alone.
enum ModelJudge {
    /// What the model may answer.
    @Generable
    enum Keepsake: String {
        case cafe
        case restaurant
        case flight
        case film
        case nothing
    }

    @Generable
    struct Verdict {
        @Guide(description: "What the person was doing in these photos, or nothing if it isn't clearly one of these")
        var keepsake: Keepsake
        @Guide(description: """
        The café or restaurant's name, the airline, or the film's title (never the cinema's name), \
        copied exactly from the nearby places or the text. For a café or restaurant, the place that \
        serves what the photos show, even if it isn't the nearest: pizza is a pizzeria or an Italian \
        place, not a burger chain; chopsticks, noodles or sushi are an Asian place, not a Greek one. \
        Empty if none of them is clearly it.
        """)
        var name: String
        @Guide(description: "Up to three other nearby places it could be, most likely first, copied exactly; empty if none")
        var others: [String]
        @Guide(description: "One short sentence saying why, naming the food or thing in the photos that decided it")
        var reason: String
    }

    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability {
            return true
        }
        return false
    }

    /// Why the model can't be used here, for the Labs screen; nil when it can.
    static var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.deviceNotEligible): "This iPhone can't run Apple Intelligence"
        case .unavailable(.appleIntelligenceNotEnabled): "Apple Intelligence is turned off in Settings"
        case .unavailable(.modelNotReady): "Apple Intelligence is still downloading"
        case .unavailable: "Apple Intelligence isn't available"
        }
    }

    static let instructions = """
    You sort moments from someone's photo library into a private journal of cafés, restaurants, \
    flights and films. For each moment you get what the photos show, any text in them and the \
    places nearby. Answer nothing unless the evidence clearly shows a coffee, a meal, a flight or a \
    film. Most moments are nothing. Use a name only if it appears in the nearby places or the text; \
    never make one up. For a film, the name is the film's title, not the cinema's. Cross-check a \
    café or restaurant against what the photos show: choose the nearby place that serves that food, \
    even if it's further away, and say what in the photos decided it (pizza is never McDonald's; \
    chopsticks point to an Asian restaurant). A place may be on another floor of the same building, \
    so distance alone doesn't decide.
    """

    /// What asking the model came to.
    enum Answer: Equatable {
        /// Not asked: no Apple Intelligence here.
        case unavailable
        /// Asked, and it couldn't answer (in the background, say, or it was busy): the rules decide,
        /// since "no answer" must never read as "nothing to keep" (#290).
        case failed
        /// It answered: a guess, or nil for nothing.
        case answered(MomentGuess?)
    }

    static func judge(_ evidence: MomentEvidence, at date: Date) async -> Answer {
        guard isAvailable else { return .unavailable }
        let session = LanguageModelSession(instructions: instructions)
        do {
            let verdict = try await session.respond(to: prompt(evidence, at: date), generating: Verdict.self).content
            return .answered(guess(from: verdict, evidence: evidence))
        } catch {
            return .failed
        }
    }

    /// The model's answer as a guess, keeping its name only if the evidence really has it.
    static func guess(from verdict: Verdict, evidence: MomentEvidence) -> MomentGuess? {
        let kind: CollectionKind
        switch verdict.keepsake {
        case .cafe: kind = .cafes
        case .restaurant: kind = .restaurants
        case .flight: kind = .airlines
        case .film: kind = .films
        case .nothing: return nil
        }
        let name = grounded(verdict.name, in: evidence)
        var reasons = ["Apple Intelligence: \(verdict.reason)"]
        if name == nil, !verdict.name.trimmingCharacters(in: .whitespaces).isEmpty {
            reasons.append("It suggested \u{201C}\(verdict.name)\u{201D}, which isn't in the evidence, so it was dropped")
        }
        // The others it weighed, if they're really nearby: to choose from before keeping (#336).
        let others = verdict.others.compactMap { grounded($0, in: evidence) }.filter { $0 != name }
        return MomentGuess(
            kind: kind, name: name, confidence: name == nil ? 0.5 : 0.8, reasons: reasons,
            alternatives: others.isEmpty ? nil : Array(others.prefix(3)),
        )
    }

    /// `name` if it appears among the nearby places or in the text (ignoring case), else nil: a
    /// language model can invent a plausible café, and a keepsake must never be made up.
    static func grounded(_ name: String, in evidence: MomentEvidence) -> String? {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard wanted.count >= 2 else { return nil }
        if let place = evidence.places.first(where: { $0.name.caseInsensitiveCompare(wanted) == .orderedSame }) {
            return place.name
        }
        let text = evidence.text.joined(separator: " ")
        return text.range(of: wanted, options: .caseInsensitive) != nil ? readable(wanted) : nil
    }

    /// A name read off a ticket in capitals ("PERFECT DAYS") as a keepsake would write it
    /// ("Perfect Days"). Names with any lower case are left as they are.
    static func readable(_ name: String) -> String {
        guard name.contains(where: \.isLetter), name == name.uppercased() else { return name }
        return name.capitalized
    }

    /// The evidence written out for the model.
    static func prompt(_ evidence: MomentEvidence, at date: Date) -> String {
        var lines: [String] = []
        let when = date.formatted(.dateTime.weekday(.wide).hour().minute())
        lines.append("When: \(when)")
        let labels = evidence.labels(above: MomentClassifier.labelThreshold).prefix(10)
            .map { "\($0.0) (\(Int($0.1 * 100))%)" }
        lines.append("The photos show: \(labels.isEmpty ? "nothing recognisable" : labels.joined(separator: ", "))")
        let text = evidence.text.prefix(20).joined(separator: " | ")
        lines.append("Text in the photos: \(text.isEmpty ? "none" : String(text.prefix(600)))")
        let places = evidence.places.prefix(8).map { "\($0.name) (\($0.kind.rawValue), \(Int($0.metres)) m)" }
        lines.append("Places nearby: \(places.isEmpty ? "none looked up" : places.joined(separator: "; "))")
        return lines.joined(separator: "\n")
    }
}
