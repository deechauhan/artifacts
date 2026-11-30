import DesignSystem
import SwiftUI

/// How the Atlas draws the world (#307): a big ink globe to roll, Apple's map, or its satellite
/// imagery. Remembered between launches.
enum AtlasStyle: String, CaseIterable, Identifiable {
    case globe
    case map
    case satellite

    static let storageKey = "atlas.style"

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .globe: "Globe"
        case .map: "Map"
        case .satellite: "Satellite"
        }
    }

    var symbol: String {
        switch self {
        case .globe: "globe.europe.africa.fill"
        case .map: "map"
        case .satellite: "mountain.2"
        }
    }
}

/// The globe's colours (#307). Saffron stays out: it's for macron bars only.
enum AtlasTheme: String, CaseIterable, Identifiable {
    /// Paper countries on a paper sea, plum ink: the stamp pad's globe.
    case paper
    /// A globe in the dark in the app's ink (plum unless another is chosen), countries you've been
    /// to glowing in its light shade.
    case night
    /// A blue sea and sandy land, plum ink.
    case ocean
    /// Every country you've been to in its own bright ink.
    case pop

    static let storageKey = "atlas.theme"

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .paper: "Paper"
        case .night: "Night"
        case .ocean: "Ocean"
        case .pop: "Pop"
        }
    }

    /// Behind the globe.
    var backdrop: some ShapeStyle {
        switch self {
        case .night:
            AnyShapeStyle(RadialGradient(
                colors: [Color(hex: InkStore.shared.ink.night.backdrop), Color(hex: "#0B080E")],
                center: .center, startRadius: 40, endRadius: 600,
            ))
        case .ocean:
            AnyShapeStyle(Color(hex: "#E6F1F4"))
        case .paper, .pop:
            AnyShapeStyle(Palette.background.color)
        }
    }

    /// Whether the backdrop is dark, for what's drawn over it.
    var isDark: Bool {
        self == .night
    }

    var colours: GlobeColours {
        switch self {
        case .paper:
            .paper
        case .night:
            Self.night(InkStore.shared.ink)
        case .ocean:
            GlobeColours(
                sea: Color(hex: "#A9D3E0"),
                land: Color(hex: "#F1E6CF"),
                edge: Color(hex: "#FFFFFF"),
                rim: Color(hex: "#3E7C93").opacity(0.5),
                shade: Color(hex: "#0F3A4A").opacity(0.18),
                visited: { _ in Palette.brand.color },
            )
        case .pop:
            GlobeColours(
                sea: Palette.surface.color,
                land: Palette.separator.color,
                edge: Palette.background.color,
                rim: Palette.brand.color.opacity(0.35),
                shade: Palette.textPrimary.color.opacity(0.08),
                visited: { Self.popInk(for: $0) },
            )
        }
    }

    /// Night in `ink`: its dark sea and land, and countries you've been to in its light shade.
    static func night(_ ink: AccentInk) -> GlobeColours {
        let shade = ink.brand.dark
        let visited = Color(red: shade.red, green: shade.green, blue: shade.blue)
        return GlobeColours(
            sea: Color(hex: ink.night.sea),
            land: Color(hex: ink.night.land),
            edge: Color(hex: ink.night.sea),
            rim: Color.white.opacity(0.35),
            shade: Color.black.opacity(0.35),
            visited: { _ in visited },
        )
    }

    /// Bright inks for Pop, one per country, the same every time.
    static let popInks = ["#6B2D8C", "#E0457B", "#2E86AB", "#3BA55C", "#E4572E", "#7B61FF", "#00A6A6", "#C0392B"]

    static func popInk(for code: String) -> Color {
        let index = code.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % popInks.count
        return Color(hex: popInks[index])
    }
}

private extension Color {
    /// A fixed colour from "#RRGGBB".
    init(hex: String) {
        let rgb = RGBColor(hex: hex)
        self.init(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}
