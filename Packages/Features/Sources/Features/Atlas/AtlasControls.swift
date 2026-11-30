import DesignSystem
import SwiftUI

/// The Atlas's two verbs, as round glass buttons down the right (#339): roll the globe out into
/// the map (or the map back up into the globe), and Through time. Everything about how it looks
/// lives in the Layers menu instead, so these stay two.
struct AtlasControls: View {
    let showsMap: Bool
    let isBusy: Bool
    let showsTimeline: Bool
    let onRoll: () -> Void
    let onTimeline: () -> Void

    var body: some View {
        GlassEffectContainer(spacing: Spacing.small) {
            VStack(spacing: Spacing.small) {
                AtlasRoundButton(
                    systemImage: showsMap ? "globe.europe.africa.fill" : "map.fill",
                    label: showsMap ? "Roll up into the globe" : "Unroll into the map",
                    identifier: showsMap ? "atlasRollUp" : "atlasUnroll",
                    action: onRoll,
                )
                .disabled(isBusy)
                AtlasRoundButton(
                    systemImage: "clock.arrow.circlepath",
                    label: "Through time",
                    identifier: "atlasTimelineButton",
                    isOn: showsTimeline,
                    action: onTimeline,
                )
            }
        }
    }
}

/// A round glass button with an icon; plum when it's on.
struct AtlasRoundButton: View {
    let systemImage: String
    let label: String
    let identifier: String
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(isOn ? Palette.onBrand.color : Palette.brand.color)
                .frame(width: 48, height: 48)
                .contentShape(Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .glassEffect(isOn ? .regular.tint(Palette.brand.color).interactive() : .regular.interactive(), in: Circle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

/// How the Atlas looks (#307): the globe's colours, or satellite for the map, and whether trips
/// are drawn. One menu, so the screen keeps only its verbs. Trip routes only appear once a trip
/// has two places with a position to join: until then the switch would change nothing.
struct AtlasLayersMenu: View {
    let showsMap: Bool
    /// Whether any trip has a route to draw.
    let hasRoutes: Bool
    @Binding var theme: AtlasTheme
    @Binding var satellite: Bool
    @Binding var routes: Bool

    var body: some View {
        Menu {
            if showsMap {
                Toggle("Satellite", systemImage: "mountain.2", isOn: $satellite)
                    .accessibilityIdentifier("atlasSatelliteToggle")
            } else {
                Picker("Colours", selection: $theme) {
                    ForEach(AtlasTheme.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                }
                .pickerStyle(.inline)
            }
            if hasRoutes {
                Section {
                    Toggle(isOn: $routes) {
                        Label {
                            Text("Trip routes")
                            Text("A dotted line through each trip's places, in the order you went")
                        } icon: {
                            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                        }
                    }
                    .accessibilityIdentifier("atlasRoutesToggle")
                }
            }
        } label: {
            Label("Layers", systemImage: "square.3.layers.3d")
        }
        .accessibilityValue(showsMap ? (satellite ? "Satellite" : "Map") : "Globe, \(theme.title)")
        .accessibilityIdentifier("atlasStyleMenu")
    }
}
