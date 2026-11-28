import Foundation
import Model
import SwiftData

/// What renaming a thing did (#281).
public enum RenameOutcome: Equatable {
    case renamed
    /// Empty, or the same name: nothing changed.
    case unchanged
    /// Another thing in the same drawer already has the name: nothing changed; merging is offered.
    case clashes(with: Item)
}

public extension Repository {
    /// Renames `item` (#281). Its entries, photos, ranking and stamps stay with it. A name another
    /// thing in its drawer already has (ignoring case and accents) isn't applied; that thing is
    /// returned, to offer merging the two.
    func rename(_ item: Item, to newName: String) throws -> RenameOutcome {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != item.name else { return .unchanged }
        if let other = (item.collection?.items ?? []).first(where: { $0.id != item.id && Self.sameName($0.name, name) }) {
            return .clashes(with: other)
        }
        item.name = name
        try save()
        return .renamed
    }

    /// Folds `item` into `target` (#281): its entries move over, `target` keeps its name and its
    /// place in any ranking, and takes `item`'s place details only where it has none. `item` goes.
    func merge(_ item: Item, into target: Item) throws {
        guard item.id != target.id else { return }
        for entry in item.entries ?? [] {
            entry.item = target
        }
        target.externalRef = target.externalRef ?? item.externalRef
        target.latitude = target.latitude ?? item.latitude
        target.longitude = target.longitude ?? item.longitude
        target.countryCode = target.countryCode ?? item.countryCode
        target.metadataJSON = target.metadataJSON ?? item.metadataJSON
        target.rankScore = target.rankScore ?? item.rankScore
        item.collection = nil
        context.delete(item)
        try save()
    }

    /// Whether two names are the same thing's, ignoring case, accents and surrounding spaces.
    static func sameName(_ lhs: String, _ rhs: String) -> Bool {
        lhs.trimmingCharacters(in: .whitespaces)
            .compare(rhs.trimmingCharacters(in: .whitespaces), options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
}
