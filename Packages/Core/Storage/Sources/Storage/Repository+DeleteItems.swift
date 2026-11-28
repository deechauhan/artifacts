import Model
import SwiftData

/// What deleting an item takes with it, for the confirmation ("its 3 entries and 2 photos").
public struct ItemFootprint: Equatable, Sendable {
    public let entries: Int
    public let photos: Int

    public init(entries: Int, photos: Int) {
        self.entries = entries
        self.photos = photos
    }
}

public extension Repository {
    /// How many entries and photos go with `item` if it's deleted.
    func footprint(of item: Item) -> ItemFootprint {
        let entries = item.entries ?? []
        return ItemFootprint(entries: entries.count, photos: entries.reduce(0) { $0 + ($1.photos?.count ?? 0) })
    }

    /// Deletes `item` with every entry and photo of it (#260). It leaves its drawer and any
    /// ranking (rankings are scores on the items themselves), and a country item un-stamps its
    /// country. Tags, people and trips stay; they just lose these entries.
    func deleteItem(_ item: Item) throws {
        for entry in item.entries ?? [] {
            for photo in entry.photos ?? [] {
                remove(photo)
            }
            entry.item = nil
            entry.trip = nil
            entry.tags = []
            entry.people = []
            context.delete(entry)
        }
        item.collection = nil
        context.delete(item)
        try save()
    }
}
