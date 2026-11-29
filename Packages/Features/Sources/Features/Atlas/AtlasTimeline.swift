import DesignSystem
import SwiftUI

/// Watch your map fill (#320): a year slider over the Atlas. The globe and the maps show only
/// what was savoured up to the year on it, and Play runs from your first year to now, a year a
/// beat. Under Reduce Motion the years change without the ink fading in.
struct AtlasTimeline: View {
    /// Your first year to this one.
    let years: ClosedRange<Int>
    @Binding var year: Int?
    @State private var playing: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How long each year shows while playing.
    static let beat: Duration = .milliseconds(900)

    private var shown: Int {
        year ?? years.upperBound
    }

    var body: some View {
        HStack(spacing: Spacing.medium) {
            Button {
                playing == nil ? play() : stop()
            } label: {
                Image(systemName: playing == nil ? "play.fill" : "pause.fill")
                    .frame(width: 28, height: 28)
            }
            .accessibilityLabel(playing == nil ? "Play through the years" : "Pause")
            .accessibilityIdentifier("atlasTimelinePlay")
            Slider(
                value: Binding(
                    get: { Double(shown) },
                    set: { value in
                        stop()
                        year = Int(value.rounded())
                    },
                ),
                in: Double(years.lowerBound) ... Double(max(years.upperBound, years.lowerBound + 1)),
                step: 1,
            )
            .tint(Palette.brand.color)
            .disabled(years.lowerBound == years.upperBound)
            .accessibilityLabel("Year")
            .accessibilityValue(String(shown))
            .accessibilityIdentifier("atlasTimelineSlider")
            Text(String(shown))
                .font(.system(.title3, design: .serif, weight: .semibold).monospacedDigit())
                .foregroundStyle(Palette.brand.color)
                .contentTransition(.numericText(value: Double(shown)))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Spacing.large)
        .padding(.vertical, Spacing.small)
        .glassEffect(.regular, in: Capsule())
        .onDisappear(perform: stop)
    }

    private func play() {
        playing = Task { @MainActor in
            for next in years {
                guard !Task.isCancelled else { return }
                if reduceMotion {
                    year = next
                } else {
                    withAnimation(.easeInOut(duration: 0.5)) { year = next }
                }
                try? await Task.sleep(for: Self.beat)
            }
            playing = nil
        }
    }

    private func stop() {
        playing?.cancel()
        playing = nil
    }
}
