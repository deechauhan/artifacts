import Foundation
import Model
import SwiftData
import Testing
@testable import Storage

@MainActor
struct EditItemTests {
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

    @Test func renamingKeepsEverythingElse() throws {
        let store = try store()
        let item = store.repository.upsertItem(named: "Prufrok", externalRef: "mk:1", in: store.cafes)
        store.repository.place(item, at: 0, in: store.cafes)
        _ = store.repository.addEntry(to: item)
        try store.repository.save()

        #expect(try store.repository.rename(item, to: "  Prufrock Coffee ") == .renamed)
        #expect(item.name == "Prufrock Coffee")
        #expect(item.externalRef == "mk:1")
        #expect(item.entries?.count == 1)
        #expect(store.repository.ranking(of: store.cafes).map(\.name) == ["Prufrock Coffee"])
    }

    @Test func emptyOrTheSameNameChangesNothing() throws {
        let store = try store()
        let item = store.repository.upsertItem(named: "Kiosk", externalRef: nil, in: store.cafes)
        #expect(try store.repository.rename(item, to: "   ") == .unchanged)
        #expect(try store.repository.rename(item, to: "Kiosk") == .unchanged)
        #expect(item.name == "Kiosk")
    }

    @Test func aNameAnotherThingHasClashesAndIsntApplied() throws {
        let store = try store()
        let original = store.repository.upsertItem(named: "Café Nero", externalRef: nil, in: store.cafes)
        let typo = store.repository.upsertItem(named: "Cafe Neor", externalRef: nil, in: store.cafes)
        #expect(try store.repository.rename(typo, to: "cafe nero") == .clashes(with: original))
        #expect(typo.name == "Cafe Neor")
    }

    @Test func mergingMovesTheEntriesAndKeepsTheTargetsRank() throws {
        let store = try store()
        let target = store.repository.upsertItem(named: "Café Nero", externalRef: nil, in: store.cafes)
        let typo = store.repository.upsertItem(named: "Cafe Neor", externalRef: "mk:9", in: store.cafes)
        typo.latitude = 51.5
        typo.longitude = -0.1
        store.repository.place(target, at: 0, in: store.cafes)
        store.repository.place(typo, at: 1, in: store.cafes)
        _ = store.repository.addEntry(to: target)
        _ = store.repository.addEntry(to: typo)
        _ = store.repository.addEntry(to: typo)
        try store.repository.save()

        try store.repository.merge(typo, into: target)

        #expect(target.entries?.count == 3)
        #expect(target.externalRef == "mk:9")
        #expect(target.latitude == 51.5)
        #expect(store.repository.ranking(of: store.cafes).map(\.name) == ["Café Nero"])
        #expect(try store.container.mainContext.fetchCount(FetchDescriptor<Item>()) == 1)
    }
}
