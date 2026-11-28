import SwiftUI

/// A photo stuck to a keepsake (#282): a white print with a wider foot, a strip of tape and a
/// small lean, so a thing you've photographed looks lived in rather than listed. Pass the
/// picture; the print is `side` points wide.
public struct PolaroidPhoto: View {
    private let photo: Image
    private let side: CGFloat
    private let tilt: Double

    public init(_ photo: Image, side: CGFloat = 72, tilt: Double = 4) {
        self.photo = photo
        self.side = side
        self.tilt = tilt
    }

    public var body: some View {
        photo
            .resizable()
            .scaledToFill()
            .frame(width: side, height: side)
            .clipped()
            .padding(.init(top: side * 0.07, leading: side * 0.07, bottom: side * 0.2, trailing: side * 0.07))
            .background(Color.white, in: RoundedRectangle(cornerRadius: 2))
            .overlay(alignment: .top) {
                // A strip of masking tape across the top edge.
                Rectangle()
                    .fill(Palette.saffron.color.opacity(0.35))
                    .frame(width: side * 0.4, height: side * 0.14)
                    .rotationEffect(.degrees(-3))
                    .offset(y: -side * 0.06)
            }
            .shadow(color: Palette.textPrimary.color.opacity(0.22), radius: 3, y: 2)
            .paperTilt(tilt)
            // The photo is decoration for the keepsake: it has its own description on the page.
            .accessibilityHidden(true)
    }
}
