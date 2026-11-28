import Model
import Storage
import SwiftData
import SwiftUI

/// The words for deleting an item (#260): "Delete Prufrock?" and what goes with it, counted in
/// the drawer's own words (visits, flights, viewings), as on the item's page.
enum ItemDeletion {
    static func title(_ name: String) -> String {
        "Delete \(name)?"
    }

    static func message(_ footprint: ItemFootprint, kind: CollectionKind) -> String {
        let undo = "This can't be undone."
        guard footprint.entries > 0 else { return "It leaves its drawer. \(undo)" }
        let entries = counted(footprint.entries, noun(for: kind))
        guard footprint.photos > 0 else {
            return "Its \(entries) \(footprint.entries == 1 ? "goes" : "go") with it. \(undo)"
        }
        return "Its \(entries) and \(counted(footprint.photos, ("photo", "photos"))) go with it. \(undo)"
    }

    private static func noun(for kind: CollectionKind) -> (String, String) {
        switch kind {
        case .films: ("viewing", "viewings")
        case .airlines: ("flight", "flights")
        case .countries, .cities, .cafes, .restaurants, .custom: ("visit", "visits")
        }
    }

    /// "one visit", "3 visits": a lone one reads better spelled out.
    private static func counted(_ count: Int, _ noun: (String, String)) -> String {
        count == 1 ? "one \(noun.0)" : "\(count) \(noun.1)"
    }
}

/// Asks "Delete Prufrock?" with what goes with it, and deletes on yes.
private struct ConfirmsItemDeletion: ViewModifier {
    @Binding var item: Item?
    var deleted: () -> Void
    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        content.confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible, presenting: item) { item in
            Button("Delete", role: .destructive) { delete(item) }
                .accessibilityIdentifier("confirmDeleteItem")
        } message: { item in
            Text(message(for: item))
        }
    }

    private var title: String {
        item.map { ItemDeletion.title($0.name) } ?? ""
    }

    private var isPresented: Binding<Bool> {
        Binding(get: { item != nil }, set: {
            if !$0 {
                item = nil
            }
        })
    }

    private func message(for item: Item) -> String {
        let footprint = Repository(context: context).footprint(of: item)
        return ItemDeletion.message(footprint, kind: item.collection?.kind ?? .custom)
    }

    private func delete(_ item: Item) {
        self.item = nil
        deleted()
        try? Repository(context: context).deleteItem(item)
    }
}

extension View {
    /// Confirms deleting `item` while it's set; `deleted` runs just before it goes.
    func confirmsItemDeletion(_ item: Binding<Item?>, deleted: @escaping () -> Void = {}) -> some View {
        modifier(ConfirmsItemDeletion(item: item, deleted: deleted))
    }
}
