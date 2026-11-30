import Foundation
import Model
import SwiftData
import Testing
@testable import Storage

@MainActor
struct CoverTests {
    private struct Store {
        let container: ModelContainer
        let repository: Repository
        let item: Item
        let cafes: ExperienceCollection
    }

    private func store() throws -> Store {
        let container = try ArtifactsStore.makeContainer(.inMemory)
        let repository = Repository(context: container.mainContext)
        let cafes = ExperienceCollection(name: "Cafés", kind: .cafes, ratingMode: .ranked)
        repository.context.insert(cafes)
        let item = repository.upsertItem(named: "Prufrock Coffee", externalRef: "mk:1", in: cafes)
        return Store(container: container, repository: repository, item: item, cafes: cafes)
    }

    private func photo(_ store: Store, on entry: Entry, taken: Double) -> Photo {
        let photo = Photo(imageData: Data([1]), thumbnailData: Data([2]), takenAt: Date(timeIntervalSince1970: taken))
        store.repository.context.insert(photo)
        photo.entry = entry
        return photo
    }

    @Test func aThingWithNoPhotosHasNoCover() throws {
        let store = try store()
        #expect(store.repository.coverPhoto(of: store.item) == nil)
    }

    @Test func withoutAChoiceTheNewestPhotoIsTheCover() throws {
        let store = try store()
        let old = store.repository.addEntry(to: store.item, date: Date(timeIntervalSince1970: 1000))
        let recent = store.repository.addEntry(to: store.item, date: Date(timeIntervalSince1970: 9000))
        _ = photo(store, on: old, taken: 1000)
        let newest = photo(store, on: recent, taken: 9000)
        try store.repository.save()
        #expect(store.repository.coverPhoto(of: store.item) === newest)
    }

    @Test func aChosenPhotoIsTheCoverUntilItsDeletedOrUnchosen() throws {
        let store = try store()
        let old = store.repository.addEntry(to: store.item, date: Date(timeIntervalSince1970: 1000))
        let recent = store.repository.addEntry(to: store.item, date: Date(timeIntervalSince1970: 9000))
        let chosen = photo(store, on: old, taken: 1000)
        let newest = photo(store, on: recent, taken: 9000)
        try store.repository.save()

        try store.repository.setCover(chosen, for: store.item)
        #expect(store.repository.coverPhoto(of: store.item) === chosen)
        #expect(store.item.chosenCoverID == chosen.id)

        // Delete the chosen one: back to the newest.
        store.repository.remove(chosen)
        try store.repository.save()
        #expect(store.repository.coverPhoto(of: store.item) === newest)

        try store.repository.setCover(nil, for: store.item)
        #expect(store.item.chosenCoverID == nil)
    }

    @Test func aCoverAndAnAddressLiveSideBySide() throws {
        let store = try store()
        let place = PlaceDetails(
            name: "Prufrock Coffee",
            externalRef: "mk:1",
            latitude: 51.5,
            longitude: -0.1,
            countryCode: "GB",
            address: "23 Leather Ln",
        )
        store.repository.upsertPlace(place, in: store.cafes)
        let entry = store.repository.addEntry(to: store.item)
        let kept = photo(store, on: entry, taken: 1)
        try store.repository.setCover(kept, for: store.item)
        #expect(store.item.placeAddress == "23 Leather Ln")

        // Finding the place again refreshes its address without losing the cover.
        let moved = PlaceDetails(
            name: "Prufrock Coffee",
            externalRef: "mk:1",
            latitude: 51.5,
            longitude: -0.1,
            countryCode: "GB",
            address: "25 Leather Ln",
        )
        store.repository.upsertPlace(moved, in: store.cafes)
        #expect(store.item.placeAddress == "25 Leather Ln")
        #expect(store.item.chosenCoverID == kept.id)
    }
}

@MainActor
struct ThingPictureTests {
    @Test func aPictureIsKeptWithItsCreditAndCanBeRemoved() throws {
        let container = try ArtifactsStore.makeContainer(.inMemory)
        let repository = Repository(context: container.mainContext)
        let countries = ExperienceCollection(name: "Countries", kind: .countries, ratingMode: .checklist)
        repository.context.insert(countries)
        let japan = repository.upsertItem(named: "Japan", externalRef: "iso:JP", in: countries)
        let page = try #require(URL(string: "https://commons.wikimedia.org/wiki/File:Flag_of_Japan.svg"))

        try repository.setPicture(Data([7]), credit: "Flag: Public domain, Wikimedia Commons", source: page, for: japan)
        #expect(japan.picture == Data([7]))
        #expect(japan.pictureCredit == "Flag: Public domain, Wikimedia Commons")
        #expect(japan.pictureSource == page)

        try repository.removePicture(from: japan)
        #expect(japan.picture == nil)
        #expect(japan.pictureCredit == nil)
        #expect(japan.pictureSource == nil)
    }
}
