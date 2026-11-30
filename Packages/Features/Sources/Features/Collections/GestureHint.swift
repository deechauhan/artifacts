import DesignSystem
import SwiftUI

/// A one-line hint for a gesture ("Swipe to turn…"), shown the first few times its screen opens
/// and then not again: once learned it's only clutter. The gestures all have visible handles and
/// buttons, so nothing is lost when it goes. VoiceOver reads it like any text (hiding text that's
/// on screen fails the accessibility audit).
struct GestureHint: View {
    let text: String
    let times: Int
    @AppStorage private var seen: Int
    /// Decided once per appearance, so the hint doesn't vanish while it's being read.
    @State private var shows: Bool?

    init(_ text: String, key: String, times: Int = 3) {
        self.text = text
        self.times = times
        _seen = AppStorage(wrappedValue: 0, "hint.\(key)")
    }

    var body: some View {
        Group {
            if shows ?? (seen < times) {
                Text(text)
                    .font(.system(.footnote, design: .serif).italic())
                    .foregroundStyle(Palette.textSecondary.color)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            guard shows == nil else { return }
            shows = seen < times
            seen += 1
        }
    }
}
