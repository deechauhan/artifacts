import Foundation
import Model
import SwiftData
import Testing
@testable import Storage

@MainActor
struct SchemaMigrationTests {
    /// A store written with the frozen V1 schema (no migration plan, as a V1 build would have
    /// created it) must open with the current build's container and keep its data.
    @Test func v1StoreOpensWithCurrentBuild() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Artifacts.store")

        do {
            let v1Schema = Schema(versionedSchema: SchemaV1.self)
            let config = ModelConfiguration("Artifacts", schema: v1Schema, url: url, cloudKitDatabase: .none)
            let v1Container = try ModelContainer(for: v1Schema, configurations: config)
            let films = SchemaV1.ExperienceCollection(name: "Films", kind: .films, ratingMode: .log)
            let film = SchemaV1.Item(name: "Perfect Days", externalRef: "tmdb:976893")
            let entry = SchemaV1.Entry(notes: "Toilets of Tokyo")
            let photo = SchemaV1.Photo(imageData: Data([1, 2, 3]), thumbnailData: Data([4]))
            for model in [films, film, entry, photo] as [any PersistentModel] {
                v1Container.mainContext.insert(model)
            }
            film.collection = films
            entry.item = film
            photo.entry = entry
            try v1Container.mainContext.save()
        }

        let current = try ArtifactsStore.makeContainer(.file(url))
        let items = try current.mainContext.fetch(FetchDescriptor<Item>())
        #expect(items.map(\.name) == ["Perfect Days"])
        #expect(items.first?.collection?.kind == .films)
        // Photos come through as photos, not videos (#299).
        let photos = try current.mainContext.fetch(FetchDescriptor<Photo>())
        #expect(photos.count == 1)
        #expect(photos.first?.imageData == Data([1, 2, 3]))
        #expect(photos.first?.isVideo == false)
        #expect(photos.first?.entry?.notes == "Toilets of Tokyo")
    }
}
