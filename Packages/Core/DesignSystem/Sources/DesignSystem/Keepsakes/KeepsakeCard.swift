import SwiftUI

/// A keepsake's view: one VoiceOver element with a spoken summary. Concrete templates
/// (passport stamp, luggage tag, later receipt, ticket stub…) conform.
public protocol KeepsakeTemplate: View {
    /// What VoiceOver says for the whole keepsake, e.g. "Passport stamp, Japan, entered 3 April 2025".
    var accessibilitySummary: String { get }
}

/// Paper for keepsakes: matte `keepsakePaper`, a faint grain, a 3pt radius and a two-layer ink
/// shadow, placed at a small deterministic tilt (none under Reduce Motion).
public struct KeepsakeCard<Content: View>: View {
    let id: String
    let tilt: Double
    let content: Content

    /// - Parameters:
    ///   - id: stable id (e.g. the entry's UUID) that fixes the tilt.
    ///   - maxTilt: lean limit in degrees (keepsakes ±2°).
    public init(id: String, maxTilt: Double = Tilt.keepsakeMax, @ViewBuilder content: () -> Content) {
        self.id = id
        tilt = Tilt.degrees(for: id, max: maxTilt)
        self.content = content()
    }

    public var body: some View {
        content
            .background(KeepsakePaper(seed: id))
            .clipShape(RoundedRectangle(cornerRadius: Radius.keepsake))
            .shadow(color: Palette.textPrimary.color.opacity(0.08), radius: 1, y: 1)
            .shadow(color: Palette.textPrimary.color.opacity(0.12), radius: 12, y: 8)
            .paperTilt(tilt)
    }
}

/// The paper fill with a subtle grain (CONCEPT §3): one 128 pt tile of dots (`PaperGrain`),
/// filled across the keepsake in a single draw, tinted with the ink colour at 5% so it suits dark
/// mode too. Each keepsake starts the tile at its own offset, so no two look alike. One fill per
/// keepsake rather than a dot per 90 pt² keeps it cheap to draw again under 3D motion (#155).
public struct KeepsakePaper: View {
    let seed: String

    public init(seed: String) {
        self.seed = seed
    }

    public var body: some View {
        Palette.keepsakePaper.color
            .overlay {
                if let tile = PaperGrain.tile {
                    let origin = PaperGrain.origin(for: seed)
                    Canvas { context, size in
                        context.opacity = 0.05
                        context.addFilter(.colorMultiply(Palette.textPrimary.color))
                        context.fill(
                            Path(CGRect(origin: .zero, size: size)),
                            with: .tiledImage(
                                Image(decorative: tile, scale: PaperGrain.scale),
                                origin: origin,
                                scale: 1,
                            ),
                        )
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }
}

/// The paper grain tile (#155): 128 pt of scattered white dots (1.1 pt across, one per 90 pt²,
/// as the grain always had), drawn once with Core Graphics and kept.
public enum PaperGrain {
    /// The tile's side, in points.
    public static let side = 128
    /// Pixels per point in the tile.
    public static let scale: CGFloat = 2

    /// Built once, the first time a keepsake is drawn.
    public static let tile: CGImage? = make()

    /// How many dots the tile holds: the old density, one per 90 pt².
    public static var dotCount: Int {
        side * side / 90
    }

    /// Where the tile starts for a keepsake with this seed: anywhere within one tile.
    public static func origin(for seed: String) -> CGPoint {
        let hash = Seed.hash(seed)
        return CGPoint(x: -Double(hash % UInt64(side)), y: -Double((hash >> 16) % UInt64(side)))
    }

    private static func make() -> CGImage? {
        let pixels = Int(CGFloat(side) * scale)
        guard let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
        ) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        let dot = 1.1 * scale
        for _ in 0 ..< dotCount {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            let x = Double(state % 10000) / 10000 * Double(pixels)
            let y = Double((state >> 20) % 10000) / 10000 * Double(pixels)
            context.fillEllipse(in: CGRect(x: x, y: y, width: dot, height: dot))
        }
        return context.makeImage()
    }
}

public extension View {
    /// A keepsake as one element that says what it is (#74). The words printed on it (RECEIPT,
    /// a stamp's country, a date in mono) are part of the artefact: they're sized to the paper,
    /// so they can't follow Dynamic Type the way text does. VoiceOver reads the summary instead,
    /// and the accessibility tree holds nothing else, so the audit doesn't take the printing for
    /// text that fails to scale. (Ignoring the children left them in that tree.)
    func keepsakeAccessibility(_ summary: String) -> some View {
        accessibilityRepresentation {
            // An element, not text: the summary isn't laid out, it's read.
            Color.clear
                .accessibilityElement()
                .accessibilityLabel(summary)
        }
    }
}
