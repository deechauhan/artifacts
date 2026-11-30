import DesignSystem
import Geo
import Model
import simd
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

    /// How long a step with something new shows while playing: long enough for the globe to turn
    /// there and the ink to flood in.
    var beat: Duration {
        switch self {
        case .month: .milliseconds(1100)
        case .year: .milliseconds(1400)
        }
    }

    /// A step where nothing new happened goes by quickly.
    var quietBeat: Duration {
        switch self {
        case .month: .milliseconds(160)
        case .year: .milliseconds(450)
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

/// What the Atlas held at each stop of Through time, worked out once when it opens, so each step
/// knows at once what's new: the countries to bloom, the places to pop in, where to turn.
struct AtlasHistory {
    let stops: [Date]
    let visited: [Set<String>]
    let places: [Set<UUID>]
    /// Where each place is, to turn the globe towards what's new.
    let points: [UUID: GeoPoint]

    static let empty = AtlasHistory(stops: [], visited: [], places: [], points: [:])

    static func build(stops: [Date], items: [Item], entries: [Entry], filter: AtlasFilter) -> AtlasHistory {
        var visited: [Set<String>] = []
        var places: [Set<UUID>] = []
        var points: [UUID: GeoPoint] = [:]
        for stop in stops {
            var until = filter
            until.until = stop
            visited.append(AtlasLogic.inkedCodes(items: items, entries: entries, filter: until))
            let pinned = AtlasLogic.places(items: items, filter: until)
            places.append(Set(pinned.map(\.id)))
            for place in pinned where points[place.id] == nil {
                points[place.id] = place.point
            }
        }
        return AtlasHistory(stops: stops, visited: visited, places: places, points: points)
    }

    /// What appeared at stop `index` that wasn't there at the stop before.
    func news(at index: Int) -> AtlasNews {
        guard stops.indices.contains(index) else { return AtlasNews(countries: [], places: []) }
        let before = index > 0 ? (visited[index - 1], places[index - 1]) : (Set<String>(), Set<UUID>())
        return AtlasNews(
            countries: visited[index].subtracting(before.0).sorted(),
            places: Array(places[index].subtracting(before.1)),
        )
    }

    /// Where the globe turns to show `news`: the middle of what's new, or nil if nothing is.
    func focus(for news: AtlasNews, world: InkGlobeWorld = .shared) -> GlobeCamera? {
        var vectors = news.places.compactMap { points[$0] }.map(GlobeSphere.vector)
        vectors += news.countries.compactMap { world.country(code: $0)?.anchor.point }.map(GlobeSphere.vector)
        guard !vectors.isEmpty else { return nil }
        let sum = vectors.reduce(SIMD3<Double>.zero, +)
        let middle = simd_length(sum) > 1e-6 ? GlobeSphere.point(sum) : GlobeSphere.point(vectors[0])
        return GlobeCamera(facing: middle)
    }
}

/// What a step of Through time brought.
struct AtlasNews: Equatable {
    let countries: [String]
    let places: [UUID]

    var isEmpty: Bool {
        countries.isEmpty && places.isEmpty
    }

    /// "2 new countries · 5 places", or nil when nothing's new.
    var words: String? {
        var parts: [String] = []
        if !countries.isEmpty {
            parts.append(countries.count == 1 ? "1 new country" : "\(countries.count) new countries")
        }
        if !places.isEmpty {
            parts.append(places.count == 1 ? "1 place" : "\(places.count) places")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Watch your map fill (#320, #338): one glass card over the Atlas with the date large, what that
/// month brought, and play, scrub and export. Playing turns the globe to each new place as its
/// ink floods in; quiet months slip by.
struct AtlasTimeline: View {
    let stops: [Date]
    @Binding var index: Int?
    @Binding var step: TimelineStep
    let news: AtlasNews
    let isPlaying: Bool
    let onPlay: () -> Void
    let onPause: () -> Void
    let onExport: () -> Void
    let onClose: () -> Void

    private var shown: Int {
        min(index ?? stops.count - 1, stops.count - 1)
    }

    private var label: String {
        stops.indices.contains(shown) ? TimelineStops.label(stops[shown], step: step) : ""
    }

    private var atEnd: Bool {
        shown >= stops.count - 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                // The date, large, so you can see time pass.
                Text(label)
                    .font(.system(size: 30, weight: .semibold, design: .serif))
                    .foregroundStyle(Palette.textPrimary.color)
                    // No rolling digits: quiet months go by faster than they could roll.
                    .contentTransition(.identity)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("atlasTimelineDate")
                Spacer(minLength: Spacing.small)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Palette.textSecondary.color)
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close Through time")
                .accessibilityIdentifier("atlasTimelineClose")
            }
            Text(news.words ?? (shown == 0 ? "Where it started" : " "))
                .typeToken(.caption)
                .foregroundStyle(Palette.textSecondary.color)
                .contentTransition(.opacity)
                .accessibilityIdentifier("atlasTimelineNews")
            controls
        }
        .padding(.horizontal, Spacing.large)
        .padding(.vertical, Spacing.medium)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.large))
    }

    private var controls: some View {
        HStack(spacing: Spacing.medium) {
            Button {
                isPlaying ? onPause() : onPlay()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : atEnd ? "arrow.counterclockwise" : "play.fill")
                    .font(.title3)
                    .foregroundStyle(Palette.onBrand.color)
                    .frame(width: 40, height: 40)
                    .background(Palette.brand.color, in: Circle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "Pause" : atEnd ? "Play again from the start" : "Play through time")
            .accessibilityIdentifier("atlasTimelinePlay")
            Slider(
                value: Binding(
                    get: { Double(shown) },
                    set: { value in
                        onPause()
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
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.brand.color)
                    .frame(width: 36, height: 36)
                    .contentShape(Circle())
            }
            .accessibilityLabel("Step and export")
            .accessibilityIdentifier("atlasTimelineMenu")
        }
    }
}
