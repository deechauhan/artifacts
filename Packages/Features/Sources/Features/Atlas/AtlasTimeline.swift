import DesignSystem
import SwiftUI

/// How far each step of Through time goes (#338).
enum TimelineStep: String, CaseIterable, Identifiable {
    case month
    case year

    static let storageKey = "atlas.timelineStep"

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .month: "By month"
        case .year: "By year"
        }
    }

    /// How long each step shows while playing.
    var beat: Duration {
        switch self {
        case .month: .milliseconds(450)
        case .year: .milliseconds(900)
        }
    }
}

/// The stops of Through time (#320, #338): the end of each month (or year) from your first entry
/// to now, and their words.
enum TimelineStops {
    static func stops(from first: Date, to now: Date, step: TimelineStep, calendar: Calendar = .current) -> [Date] {
        let component: Calendar.Component = step == .month ? .month : .year
        guard var start = calendar.dateInterval(of: component, for: first)?.start else { return [now] }
        var stops: [Date] = []
        while start <= now {
            guard let next = calendar.date(byAdding: component, value: 1, to: start) else { break }
            stops.append(min(next.addingTimeInterval(-1), now))
            start = next
        }
        return stops.isEmpty ? [now] : stops
    }

    /// "May 2024", or "2024".
    static func label(_ date: Date, step: TimelineStep) -> String {
        step == .month ? date.formatted(.dateTime.month(.wide).year()) : date.formatted(.dateTime.year())
    }
}

/// Watch your map fill (#320, #338): a slider through time over the Atlas, by month or by year,
/// with the date large in the corner. Play runs from your first entry to now; Export makes it a
/// video. Under Reduce Motion the steps change without the ink fading in.
struct AtlasTimeline: View {
    let stops: [Date]
    @Binding var index: Int?
    @Binding var step: TimelineStep
    let onExport: () -> Void
    @State private var playing: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shown: Int {
        min(index ?? stops.count - 1, stops.count - 1)
    }

    private var label: String {
        stops.indices.contains(shown) ? TimelineStops.label(stops[shown], step: step) : ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            // The date, large in the corner, so you can see time pass.
            Text(label)
                .font(.system(size: 34, weight: .semibold, design: .serif))
                .foregroundStyle(Palette.brand.color)
                .padding(.horizontal, Spacing.medium)
                .padding(.vertical, Spacing.xxs)
                .glassEffect(.regular, in: Capsule())
                .contentTransition(.numericText())
                .accessibilityIdentifier("atlasTimelineDate")
            HStack(spacing: Spacing.medium) {
                Button {
                    playing == nil ? play() : stop()
                } label: {
                    Image(systemName: playing == nil ? "play.fill" : "pause.fill")
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel(playing == nil ? "Play through time" : "Pause")
                .accessibilityIdentifier("atlasTimelinePlay")
                Slider(
                    value: Binding(
                        get: { Double(shown) },
                        set: { value in
                            stop()
                            index = Int(value.rounded())
                        },
                    ),
                    in: 0 ... Double(max(stops.count - 1, 1)),
                    step: 1,
                )
                .tint(Palette.brand.color)
                .disabled(stops.count < 2)
                .accessibilityLabel(step == .month ? "Month" : "Year")
                .accessibilityValue(label)
                .accessibilityIdentifier("atlasTimelineSlider")
                Menu {
                    Picker("Step", selection: $step) {
                        ForEach(TimelineStep.allCases) { Text($0.title).tag($0) }
                    }
                    Button("Export as a video", systemImage: "square.and.arrow.up", action: onExport)
                        .accessibilityIdentifier("atlasTimelineExport")
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("Step and export")
                .accessibilityIdentifier("atlasTimelineMenu")
            }
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, Spacing.small)
            .glassEffect(.regular, in: Capsule())
        }
        .onChange(of: step) { stop() }
        .onDisappear(perform: stop)
    }

    private func play() {
        let beat = step.beat
        playing = Task { @MainActor in
            for next in stops.indices {
                guard !Task.isCancelled else { return }
                if reduceMotion {
                    index = next
                } else {
                    withAnimation(.easeInOut(duration: 0.3)) { index = next }
                }
                try? await Task.sleep(for: beat)
            }
            playing = nil
        }
    }

    private func stop() {
        playing?.cancel()
        playing = nil
    }
}
