import Foundation
import Model
import Storage
import SwiftData
import Testing
@testable import Features

/// "Type it, it's logged" (#316): what's kept of the model's reading, and how a draft is sealed.
@MainActor
struct WrittenKeepsakeTests {
    private let now = Date(timeIntervalSinceReferenceDate: 816_000_000)

    private struct Store {
        let container: ModelContainer
        let repository: Repository
        let collections: [ExperienceCollection]
    }

    private func store() throws -> Store {
        let container = try ArtifactsStore.makeContainer(.inMemory)
        let repository = Repository(context: container.mainContext)
        try BuiltInCollections.seedIfNeeded(in: repository.context)
        return try Store(container: container, repository: repository, collections: repository.collections())
    }

    private func reading(
        _ kind: SentenceReader.Kind, name: String, date: String = "", people: [String] = [], rating: Int = 0,
    ) -> SentenceReader.Reading {
        SentenceReader.Reading(
            kind: kind,
            collection: "",
            name: name,
            date: date,
            people: people,
            tags: ["Cosy"],
            rating: rating,
            note: "flat white",
        )
    }

    @Test func aReadingBecomesADraftInItsDrawer() throws {
        let store = try store()
        let collections = store.collections
        try withExtendedLifetime(store.container) {
            let sentence = "flat white at Prufrock with Asha yesterday, 4 stars"
            let yesterday = now.addingTimeInterval(-86400).formatted(.iso8601.year().month().day())
            let draft = SentenceReader.draft(
                from: reading(.cafe, name: "Prufrock", date: yesterday, people: ["Asha"], rating: 4),
                sentence: sentence, collections: collections, now: now,
            )
            #expect(collections.first { $0.id == draft.collectionID }?.kind == .cafes)
            #expect(draft.name == "Prufrock")
            #expect(draft.people == ["Asha"])
            #expect(draft.rating == 4)
            #expect(draft.tags == ["cosy"])
            #expect(Calendar.current.isDate(draft.date, inSameDayAs: now.addingTimeInterval(-86400)))
        }
    }

    /// Never anything the sentence doesn't say: a made-up name or person is dropped, and a date
    /// in the future (or unreadable) is today.
    @Test func nothingIsInvented() throws {
        let store = try store()
        let collections = store.collections
        try withExtendedLifetime(store.container) {
            let draft = SentenceReader.draft(
                from: reading(.film, name: "Oppenheimer", date: "2099-01-01", people: ["Sam"], rating: 9),
                sentence: "watched a film with Asha", collections: collections, now: now,
            )
            #expect(draft.name.isEmpty)
            #expect(draft.people.isEmpty)
            #expect(draft.rating == nil)
            #expect(draft.date == now)
            #expect(SentenceReader.day("not a date", now: now) == now)
        }
    }

    @Test func sealingReusesWhatsInTheDrawerAndStampsCountries() throws {
        let store = try store()
        let repository = store.repository
        let collections = store.collections
        try withExtendedLifetime(store.container) {
            let cafes = try #require(collections.first { $0.kind == .cafes })
            let monmouth = repository.upsertItem(named: "Monmouth", externalRef: nil, in: cafes)
            let draft = WrittenDraft(
                collectionID: cafes.id,
                name: "monmouth",
                date: now,
                people: ["Asha"],
                tags: [],
                rating: 4,
                note: "",
            )
            let entry = try repository.seal(draft, in: cafes)
            #expect(entry.item?.id == monmouth.id)
            #expect(entry.people?.map(\.name) == ["Asha"])
            let countries = try #require(collections.first { $0.kind == .countries })
            let stamp = try repository.seal(
                WrittenDraft(collectionID: countries.id, name: "japan", date: now, people: [], tags: [], rating: nil, note: ""),
                in: countries,
            )
            #expect(stamp.item?.countryCode == "JP")
            #expect(stamp.item?.name == "Japan")
        }
    }
}
