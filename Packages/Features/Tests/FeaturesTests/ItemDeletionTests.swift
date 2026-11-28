import Model
import Storage
import Testing
@testable import Features

struct ItemDeletionTests {
    @Test func theTitleNamesTheThing() {
        #expect(ItemDeletion.title("Prufrock") == "Delete Prufrock?")
    }

    @Test(arguments: [
        (CollectionKind.cafes, 0, 0, "It leaves its drawer. This can't be undone."),
        (CollectionKind.cafes, 1, 0, "Its one visit goes with it. This can't be undone."),
        (CollectionKind.restaurants, 3, 2, "Its 3 visits and 2 photos go with it. This can't be undone."),
        (CollectionKind.films, 2, 1, "Its 2 viewings and one photo go with it. This can't be undone."),
        (CollectionKind.airlines, 4, 0, "Its 4 flights go with it. This can't be undone."),
    ])
    func theMessageCountsWhatGoesInTheDrawersWords(kind: CollectionKind, entries: Int, photos: Int, expected: String) {
        #expect(ItemDeletion.message(ItemFootprint(entries: entries, photos: photos), kind: kind) == expected)
    }
}
