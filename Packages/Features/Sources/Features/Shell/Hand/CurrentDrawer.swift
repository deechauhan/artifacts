import Foundation
import Model
import SwiftUI

/// The drawer you're in, if any: an open drawer (riffle or spread) or one of its items' pages
/// claims it while on screen. A tap on the savour pill there draws that drawer's blank straight
/// away instead of asking which (#259).
@MainActor
@Observable
final class CurrentDrawer {
    private(set) var collectionID: UUID?
    /// Which screen claimed it. Pushing an item's page shows the page before the drawer
    /// disappears, so only the screen that holds the claim may release it.
    private var owner: UUID?

    func claim(_ collectionID: UUID, by owner: UUID) {
        self.collectionID = collectionID
        self.owner = owner
    }

    func release(by owner: UUID) {
        guard self.owner == owner else { return }
        collectionID = nil
        self.owner = nil
    }
}

/// Claims the current drawer for `collection` while this screen is on screen.
private struct ClaimsDrawer: ViewModifier {
    let collectionID: UUID?
    @Environment(CurrentDrawer.self) private var current: CurrentDrawer?
    @State private var identity = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear(perform: claim)
            .onChange(of: collectionID) { _, _ in claim() }
            .onDisappear { current?.release(by: identity) }
    }

    private func claim() {
        guard let collectionID else {
            current?.release(by: identity)
            return
        }
        current?.claim(collectionID, by: identity)
    }
}

extension View {
    /// While on screen, a tap on the savour pill draws `collection`'s blank.
    func claimsDrawer(_ collection: ExperienceCollection?) -> some View {
        modifier(ClaimsDrawer(collectionID: collection?.id))
    }
}
