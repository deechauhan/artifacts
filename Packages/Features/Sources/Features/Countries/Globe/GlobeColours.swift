import DesignSystem
import SwiftUI

/// The colours an ink globe is drawn in: the stamp pad's paper globe, or one of the Atlas's
/// themes (#307).
struct GlobeColours {
    var sea: Color
    var land: Color
    /// The line between countries.
    var edge: Color
    /// The ball's outline, and the shade towards it.
    var rim: Color
    var shade: Color
    /// The ink for a country you've been to.
    var visited: @Sendable (String) -> Color

    /// Paper countries on a paper sea, the visited ones in plum ink.
    static var paper: GlobeColours {
        GlobeColours(
            sea: Palette.surface.color,
            land: Palette.separator.color,
            edge: Palette.background.color,
            rim: Palette.brand.color.opacity(0.35),
            shade: Palette.textPrimary.color.opacity(0.1),
            visited: { _ in Palette.brand.color },
        )
    }
}
