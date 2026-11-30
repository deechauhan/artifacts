import Foundation
import Observation

/// The ink the app is written in: plum by default, or one of a few others (chosen in Settings).
/// It's the brand colour (buttons, links, ranks, the ā seal, visited countries) and its wash.
/// Keepsakes keep their collections' own inks, saffron stays the macron's spark, and the
/// aubergine field (the icon, onboarding, share cards) stays as it is. Every ink passes WCAG AA
/// on every paper in light and dark (`DesignSystemTests`), so text stays readable whichever is
/// chosen; that's why it's a short list rather than any colour.
public enum AccentInk: String, CaseIterable, Identifiable, Sendable {
    case plum
    case ink
    case jade
    case terracotta
    case graphite
    case rose

    public static let storageKey = "appearance.ink"

    public var id: String {
        rawValue
    }

    public var title: String {
        switch self {
        case .plum: "Plum"
        case .ink: "Ink blue"
        case .jade: "Jade"
        case .terracotta: "Terracotta"
        case .graphite: "Graphite"
        case .rose: "Rose"
        }
    }

    /// The ink itself, for text, buttons and marks.
    public var brand: ColorToken {
        switch self {
        case .plum: ColorToken("brand", light: "#6B2D8C", dark: "#C9A3EC")
        case .ink: ColorToken("brand", light: "#2B4C9B", dark: "#A3B8F5")
        case .jade: ColorToken("brand", light: "#1F6A4E", dark: "#86D6B2")
        case .terracotta: ColorToken("brand", light: "#A13F28", dark: "#F3A88F")
        case .graphite: ColorToken("brand", light: "#3D4550", dark: "#C5CCD5")
        case .rose: ColorToken("brand", light: "#A62F62", dark: "#F4A6C6")
        }
    }

    /// A pale wash of it, behind selected things.
    public var wash: ColorToken {
        switch self {
        case .plum: ColorToken("plumWash", light: "#EFE3F5", dark: "#2F2140")
        case .ink: ColorToken("plumWash", light: "#E4EAF7", dark: "#1E2742")
        case .jade: ColorToken("plumWash", light: "#E0F0E8", dark: "#1A3129")
        case .terracotta: ColorToken("plumWash", light: "#F7E5DF", dark: "#3A231C")
        case .graphite: ColorToken("plumWash", light: "#E8EBEE", dark: "#292D33")
        case .rose: ColorToken("plumWash", light: "#F7E2EB", dark: "#381C29")
        }
    }

    /// The Atlas's Night globe in this ink: its sea, its land, and the top of the dark behind it.
    public var night: NightInk {
        switch self {
        case .plum: NightInk(sea: "#2A1036", land: "#4B2A5E", backdrop: "#3A1748")
        case .ink: NightInk(sea: "#0F1A36", land: "#2A3A63", backdrop: "#172650")
        case .jade: NightInk(sea: "#0C261D", land: "#24493A", backdrop: "#123528")
        case .terracotta: NightInk(sea: "#2E140D", land: "#59301F", backdrop: "#3E1B12")
        case .graphite: NightInk(sea: "#16191D", land: "#343A42", backdrop: "#22262B")
        case .rose: NightInk(sea: "#2E0F1D", land: "#5A2A40", backdrop: "#3E1528")
        }
    }
}

/// An ink's Night globe colours, as hex.
public struct NightInk: Sendable, Equatable {
    public let sea: String
    public let land: String
    public let backdrop: String
}

/// The chosen ink, remembered, and observed: a view that draws in `Palette.brand` reads it, so
/// choosing another redraws every such view in place, with nothing to rebuild or reopen.
@Observable
public final class InkStore: @unchecked Sendable {
    public static let shared = InkStore()

    public var ink: AccentInk {
        didSet {
            UserDefaults.standard.set(ink.rawValue, forKey: AccentInk.storageKey)
        }
    }

    init(defaults: UserDefaults = .standard) {
        ink = defaults.string(forKey: AccentInk.storageKey).flatMap(AccentInk.init(rawValue:)) ?? .plum
    }
}
