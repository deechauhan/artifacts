import Model
import Storage
import SwiftData
import SwiftUI

/// Edit a thing's name (#281): an alert with its name to change. A name another thing in the
/// drawer already has offers to merge the two instead, since they're the same place.
private struct RenamesItem: ViewModifier {
    let item: Item
    @Binding var isRenaming: Bool
    /// The item has been merged into another and is gone: go back.
    let merged: () -> Void
    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var clash: Item?

    private var repository: Repository {
        Repository(context: context)
    }

    func body(content: Content) -> some View {
        content
            .alert("Edit name", isPresented: $isRenaming) {
                TextField("Name", text: $name)
                    .accessibilityIdentifier("itemNameField")
                Button("Cancel", role: .cancel) {}
                Button("Save", action: save)
                    .accessibilityIdentifier("saveItemName")
            } message: {
                Text("Its entries, photos and place in the ranking stay with it.")
            }
            .onChange(of: isRenaming) { _, isOn in
                if isOn {
                    name = item.name
                }
            }
            .confirmationDialog(
                clash.map { "There's already \($0.name) in \(item.collection?.name ?? "this drawer")" } ?? "",
                isPresented: Binding(get: { clash != nil }, set: {
                    if !$0 {
                        clash = nil
                    }
                }),
                titleVisibility: .visible,
                presenting: clash,
            ) { other in
                Button("Merge into \(other.name)") { merge(into: other) }
                    .accessibilityIdentifier("mergeItems")
                Button("Cancel", role: .cancel) {}
            } message: { other in
                Text("They become one: \(item.name)'s entries join \(other.name), which keeps its place in the ranking.")
            }
    }

    private func save() {
        guard case let .clashes(other)? = try? repository.rename(item, to: name) else { return }
        // Asked once the alert has gone: a dialog shown while it's still closing is dropped.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            clash = other
        }
    }

    private func merge(into other: Item) {
        merged()
        try? repository.merge(item, into: other)
    }
}

extension View {
    /// Shows "Edit name" for `item` while `isRenaming`; `merged` runs just before the item is
    /// folded into another one with the same name.
    func renamesItem(_ item: Item, isRenaming: Binding<Bool>, merged: @escaping () -> Void) -> some View {
        modifier(RenamesItem(item: item, isRenaming: isRenaming, merged: merged))
    }
}
