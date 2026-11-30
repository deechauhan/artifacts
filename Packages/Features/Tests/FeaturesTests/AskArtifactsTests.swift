import Foundation
import Model
import Storage
import SwiftData
import Testing
@testable import Features

/// Ask your Artifacts (#317): what's kept of the model's reading, and how the answer is found.
@MainActor
struct AskArtifactsTests {
    private func reading(
        kinds: [AskArtifacts.Kind] = [], countries: [String] = [], place: String = "", people: [String] = [],
        from first: Int = 0, to last: Int = 0, loved: Bool = false,
    ) -> AskArtifacts.Question {
        AskArtifacts.Question(
            kinds: kinds,
            countries: countries,
            place: place,
            people: people,
            tags: [],
            fromYear: first,
            toYear: last,
            loved: loved,
        )
    }

    @Test func aQuestionBecomesAFilterOfOnlyWhatItSays() {
        let query = AskArtifacts.query(
            from: reading(
                kinds: [.cafe],
                countries: ["Spain", "France"],
                people: ["Asha", "Sam"],
                from: 2025,
                to: 2025,
                loved: true,
            ),
            question: "cafés I loved in Spain with Asha last year",
            thisYear: 2026,
        )
        #expect(query.kinds == [.cafes])
        // France and Sam aren't in the question.
        #expect(query.countries == ["ES"])
        #expect(query.people == ["Asha"])
        #expect(query.fromYear == 2025)
        #expect(query.loved)
        #expect(query.chips.map(\.title).contains("in 2025"))
    }

    @Test func yearsThatCantBeAreLeftOut() {
        let query = AskArtifacts.query(from: reading(from: 3000, to: 0), question: "films", thisYear: 2026)
        #expect(query.fromYear == nil)
        #expect(query.toYear == nil)
    }

    @Test func theAnswerIsOnlyThingsYouveKeptThatMatch() throws {
        let container = try ArtifactsStore.makeContainer(.inMemory)
        try withExtendedLifetime(container) {
            let repository = Repository(context: container.mainContext)
            try BuiltInCollections.seedIfNeeded(in: repository.context)
            let cafes = try #require(try repository.collections().first { $0.kind == .cafes })
            let films = try #require(try repository.collections().first { $0.kind == .films })
            let madrid = repository.upsertItem(named: "Café Madrid", externalRef: nil, in: cafes)
            madrid.countryCode = "ES"
            let loved = repository.addEntry(to: madrid, date: Date(timeIntervalSinceReferenceDate: 790_000_000), rating: 5)
            loved.people = [Person(name: "Asha")]
            let london = repository.upsertItem(named: "Monmouth", externalRef: nil, in: cafes)
            london.countryCode = "GB"
            repository.addEntry(to: london, date: .now, rating: 5)
            repository.addEntry(to: repository.upsertItem(named: "Past Lives", externalRef: nil, in: films), date: .now)
            let items = try repository.context.fetch(FetchDescriptor<Item>())

            var query = AskQuery()
            query.kinds = [.cafes]
            query.countries = ["ES"]
            query.loved = true
            #expect(query.answer(in: items).map(\.name) == ["Café Madrid"])
            query.people = ["asha"]
            #expect(query.answer(in: items).map(\.name) == ["Café Madrid"])
            query.people = ["Sam"]
            #expect(query.answer(in: items).isEmpty)
            // Taking chips off widens it again.
            query.remove("person:Sam")
            query.remove("country:ES")
            #expect(Set(query.answer(in: items).map(\.name)) == ["Café Madrid", "Monmouth"])
        }
    }
}
