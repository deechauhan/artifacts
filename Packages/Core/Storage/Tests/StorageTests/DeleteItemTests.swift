import Foundation
import Model
import SwiftData
import Testing
@testable import Storage

@MainActor
struct DeleteItemTests {
    /// The container is kept alongside: an in-memory store goes when its container does.
    private struct Store {
        let container: ModelContainer
        let repository: Repository
        let cafes: ExperienceCollection
    }

    private func store() throws -> Store {
        let container = try ArtifactsStore.makeContainer(.inMemory)
        let repository = Repository(context: container.mainContext)
        let cafes = ExperienceCollection(name: "Cafés", kind: .cafes, ratingMode: .ranked)
        repository.context.insert(cafes)
        return Store(container: container, repository: repository, cafes: cafes)
    }

    @Test func theItemGoesWithItsEntriesAndPhotosButTagsPeopleAndTripsStay() throws {
        let store = try store()
        let (repository, cafes, context) = (store.repository, store.cafes, store.container.mainContext)
        let item = repository.upsertItem(named: "Prufrock", externalRef: nil, in: cafes)
        let first = repository.addEntry(to: item, notes: "flat white")
        let second = repository.addEntry(to: item, notes: "again")
        let person = Person(name: "Ana")
        let trip = Trip(name: "London")
        let photo = Photo(imageData: Data([1]), thumbnailData: Data([2]))
        for model in [person, trip, photo] as [any PersistentModel] {
            context.insert(model)
        }
        first.people = [person]
        second.trip = trip
        photo.entry = first
        try repository.save()

        #expect(repository.footprint(of: item) == ItemFootprint(entries: 2, photos: 1))
        try repository.deleteItem(item)

        #expect(try context.fetchCount(FetchDescriptor<Item>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Entry>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Photo>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Person>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<Trip>()) == 1)
        #expect((cafes.items ?? []).isEmpty)
    }

    @Test func itLeavesTheRankingAndTheOthersKeepTheirOrder() throws {
        let store = try store()
        let (repository, cafes) = (store.repository, store.cafes)
        let names = ["Alpha", "Bravo", "Charlie"]
        for (position, name) in names.enumerated() {
            let item = repository.upsertItem(named: name, externalRef: nil, in: cafes)
            repository.place(item, at: position, in: cafes)
        }
        try repository.save()
        let bravo = try #require(repository.ranking(of: cafes).first { $0.name == "Bravo" })

        try repository.deleteItem(bravo)

        #expect(repository.ranking(of: cafes).map(\.name) == ["Alpha", "Charlie"])
    }

    @Test func anItemWithNothingLoggedHasAnEmptyFootprint() throws {
        let store = try store()
        let (repository, cafes) = (store.repository, store.cafes)
        let item = repository.upsertItem(named: "Kiosk", externalRef: nil, in: cafes)
        #expect(repository.footprint(of: item) == ItemFootprint(entries: 0, photos: 0))
    }
}
