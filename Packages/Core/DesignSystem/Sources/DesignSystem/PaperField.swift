import SwiftUI

/// A text field on raised paper (the app's own field, not the system's rounded border, which is
/// pure white or pure black and looks like a hole in the aubergine dark mode).
public struct PaperFieldStyle: TextFieldStyle {
    public init() {}

    // swiftlint:disable:next identifier_name
    public func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, Spacing.small + 2)
            .background(Palette.surfaceRaised.color, in: RoundedRectangle(cornerRadius: Radius.medium))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.medium)
                    .strokeBorder(Palette.separator.color, lineWidth: 0.5),
            )
    }
}

public extension TextFieldStyle where Self == PaperFieldStyle {
    /// A field on raised paper.
    static var paper: PaperFieldStyle {
        PaperFieldStyle()
    }
}
