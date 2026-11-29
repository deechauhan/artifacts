import Foundation
import FoundationModels
import Geo
import Model
import Storage

/// "Type it, it's logged" (#316): one written sentence ("flat white at Prufrock with Asha
/// yesterday, 4 stars") read by Apple's on-device model into a draft keepsake, to confirm before
/// it's sealed. Nothing leaves the phone, and nothing is saved until you say so.
struct WrittenDraft: Equatable {
    var collectionID: UUID?
    var name: String
    var date: Date
    var people: [String]
    var tags: [String]
    /// 1–5, or nil.
    var rating: Int?
    var note: String
}

enum SentenceReader {
    /// What kind of thing the sentence is about.
    @Generable
    enum Kind: String {
        case cafe
        case restaurant
        case country
        case city
        case flight
        case film
        case other
    }

    @Generable
    struct Reading {
        @Guide(description: "What kind of thing was savoured")
        var kind: Kind
        @Guide(description: """
        For kind other: which of the person's own collections it belongs in, copied from the list given. \
        Empty otherwise.
        """)
        var collection: String
        @Guide(description: """
        The thing's name exactly as written: the café or restaurant, the country, the city, the airline, \
        or the film's title. Not the drink or the dish.
        """)
        var name: String
        @Guide(description: "The day it happened as yyyy-MM-dd, worked out from today's date; today if not said")
        var date: String
        @Guide(description: "Names of the people they were with, as written")
        var people: [String]
        @Guide(description: "A few short lowercase tags for what it was like, only if the sentence says so")
        var tags: [String]
        @Guide(description: "Stars out of 5 if the sentence gives a rating, else 0", .range(0 ... 5))
        var rating: Int
        @Guide(description: "Anything else worth keeping as a note (the drink, the dish, a feeling), else empty")
        var note: String
    }

    static var isAvailable: Bool {
        ModelJudge.isAvailable
    }

    static let instructions = """
    You turn one sentence someone wrote about something they enjoyed into a keepsake for their \
    private journal: a café, restaurant, country, city, flight (the airline) or film, or one of \
    their own collections. Use only what the sentence says; never invent a name, a person or a rating.
    """

    /// The sentence as a draft, or nil if the model isn't there or can't make it out.
    @MainActor
    static func read(_ sentence: String, collections: [ExperienceCollection], now: Date = .now) async -> WrittenDraft? {
        guard isAvailable else { return nil }
        let custom = collections.filter { $0.kind == .custom }.map(\.name)
        let today = now.formatted(.iso8601.year().month().day())
        let weekday = now.formatted(.dateTime.weekday(.wide))
        let prompt = """
        Today is \(weekday), \(today).
        Their own collections: \(custom.isEmpty ? "none" : custom.joined(separator: ", ")).
        Sentence: \(sentence)
        """
        let session = LanguageModelSession(instructions: instructions)
        guard let reading = try? await session.respond(to: prompt, generating: Reading.self).content else { return nil }
        return draft(from: reading, sentence: sentence, collections: collections, now: now)
    }

    /// Turns the model's reading into a draft: its collection, a date that isn't in the future,
    /// and nothing the sentence doesn't hold (a name or person not in it is dropped).
    static func draft(from reading: Reading, sentence: String, collections: [ExperienceCollection], now: Date) -> WrittenDraft {
        let written = sentence.lowercased()
        let name = reading.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return WrittenDraft(
            collectionID: collection(for: reading.kind, named: reading.collection, in: collections)?.id,
            name: written.contains(name.lowercased()) ? name : "",
            date: day(reading.date, now: now),
            people: reading.people.map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && written.contains($0.lowercased()) },
            tags: reading.tags.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
            rating: (1 ... 5).contains(reading.rating) ? reading.rating : nil,
            note: reading.note.trimmingCharacters(in: .whitespacesAndNewlines),
        )
    }

    static func collection(for kind: Kind, named name: String, in collections: [ExperienceCollection]) -> ExperienceCollection? {
        let wanted: CollectionKind? = switch kind {
        case .cafe: .cafes
        case .restaurant: .restaurants
        case .country: .countries
        case .city: .cities
        case .flight: .airlines
        case .film: .films
        case .other: nil
        }
        if let wanted {
            return collections.first { $0.kind == wanted }
        }
        return collections.first { $0.kind == .custom && $0.name.caseInsensitiveCompare(name) == .orderedSame }
            ?? collections.first { $0.kind == .custom }
    }

    /// "2026-11-28" as a day; today when it can't be read, and never after today.
    static func day(_ text: String, now: Date) -> Date {
        guard let date = try? Date(text, strategy: .iso8601.year().month().day()) else { return now }
        let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
        return min(noon, now)
    }
}

extension Repository {
    /// Seals a written draft (#316) into `collection`: the thing already in the drawer by that name,
    /// else a new one (a country is stamped by its code); a ranked newcomer goes in unranked and
    /// duels the next time you savour it.
    @discardableResult
    func seal(_ draft: WrittenDraft, in collection: ExperienceCollection) throws -> Entry {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let existing = items(in: collection).first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        let item: Item
        if let existing {
            item = existing
        } else if collection.kind == .countries, let country = CountryCatalog.shared.search(name).first {
            item = upsertItem(named: country.name, externalRef: "iso:\(country.code)", in: collection)
            item.countryCode = country.code
        } else {
            item = upsertItem(named: name, externalRef: nil, in: collection)
        }
        let savouring = Savouring(
            date: draft.date,
            rating: collection.ratingMode == .stars ? draft.rating.map(Double.init) : nil,
            note: draft.note,
            people: draft.people,
            tags: draft.tags,
        )
        return try savour(item, savouring)
    }
}
