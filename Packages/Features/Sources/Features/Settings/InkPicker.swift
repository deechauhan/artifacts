import DesignSystem
import SwiftUI

/// The app's ink (Settings): a row of ā seals, one in each ink you can choose. Tap one and the
/// whole app is written in it at once (buttons, links, ranks, the seal, visited countries and the
/// Night globe). Keepsakes keep their collections' own colours.
struct InkPicker: View {
    @Bindable private var store = InkStore.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack(spacing: 0) {
                ForEach(AccentInk.allCases) { ink in
                    seal(ink)
                    if ink != AccentInk.allCases.last {
                        Spacer(minLength: Spacing.xs)
                    }
                }
            }
            .padding(.vertical, Spacing.xs)
            Text(store.ink.title)
                .font(.system(.headline, design: .serif))
                .foregroundStyle(Palette.brand.color)
                .contentTransition(.opacity)
            Text("Buttons, links, ranks and the map. Your keepsakes keep their own colours.")
                .typeToken(.caption)
                .foregroundStyle(Palette.textSecondary.color)
        }
    }

    private func seal(_ ink: AccentInk) -> some View {
        let isChosen = store.ink == ink
        let shade = scheme == .dark ? ink.brand.dark : ink.brand.light
        let colour = Color(red: shade.red, green: shade.green, blue: shade.blue)
        return Button {
            withAnimation(.snappy) { store.ink = ink }
        } label: {
            Text("ā")
                .font(.system(size: 20, weight: .heavy, design: .serif))
                .foregroundStyle(Palette.onBrand.color)
                .frame(width: 40, height: 40)
                .background(colour, in: Circle())
                .padding(3)
                .overlay(Circle().strokeBorder(isChosen ? colour : .clear, lineWidth: 2))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ink.title)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("ink-\(ink.rawValue)")
    }
}
