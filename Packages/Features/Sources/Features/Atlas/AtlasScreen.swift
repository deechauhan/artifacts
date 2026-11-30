import DesignSystem
import Geo
import MapKit
import Model
import SwiftData
import SwiftUI

/// The Atlas (#49, #307): everything you've savoured in one view. Every country you've been to
/// washed in ink and every place pinned in its collection's colour, on a big ink globe to roll
/// (in a choice of colours) that unrolls into Apple's map (#339). Tap a country to see what
/// you've savoured there, a pin for that place. Through time (#338) plays your map filling up.
/// The ink is drawn from the bundled outlines, so it's there offline.
struct AtlasScreen: View {
    @AppStorage(AtlasStyle.storageKey) private var style = AtlasStyle.globe
    @AppStorage(AtlasTheme.storageKey) private var theme = AtlasTheme.night
    /// Whether the map shows satellite imagery when it's unrolled.
    @AppStorage("atlas.satellite") private var satellite = false
    @AppStorage(AtlasLogic.routesKey) private var showsRoutes = true
    @AppStorage(TimelineStep.storageKey) private var timelineStep = TimelineStep.month
    @Query private var items: [Item]
    @Query private var entries: [Entry]
    @Query private var trips: [Trip]
    @State private var store = AtlasFilterStore.shared
    @State private var sheet: AtlasSheet?
    @State private var stage: AtlasStage
    /// What the map shows now, for grouping the pins.
    @State private var region: AtlasRegion?
    /// The Atlas's full-screen size, for framing the morph and the map.
    @State private var size = CGSize.zero
    @State private var timeline = AtlasTimelineState()
    @State private var exportingTimelapse = false
    /// Through time playing.
    @State private var playing: Task<Void, Never>?
    /// Bumped by the Unroll button: the globe answers with where it faces.
    @State private var unrollRequests = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AtlasRequest.self) private var request: AtlasRequest?

    init() {
        let stored = UserDefaults.standard.string(forKey: AtlasStyle.storageKey).flatMap(AtlasStyle.init(rawValue:))
        _stage = State(initialValue: AtlasStage(showsMap: (stored ?? .globe) != .globe))
    }

    var body: some View {
        NavigationStack {
            atlas
                .navigationTitle("Atlas")
                .navigationBarTitleDisplayModeInline()
                .toolbar { toolbar }
        }
        .onChange(of: stage.showing) { _, showing in
            style = showing == .map ? .map : .globe
        }
        .onAppear {
            // Satellite used to be a style of its own.
            if style == .satellite {
                satellite = true
                style = .map
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeadingCompat) {
            AtlasLayersMenu(
                showsMap: stage.showing == .map,
                hasRoutes: !AtlasLogic.routes(trips: trips, filter: store.filter).isEmpty,
                theme: $theme,
                satellite: $satellite,
                routes: $showsRoutes,
            )
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                sheet = .poster
            } label: {
                Label("Share your globe", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("atlasShareGlobe")
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                sheet = .filters
            } label: {
                Label(
                    "Filter",
                    systemImage: store.filter.isActive
                        ? "line.3.horizontal.decrease.circle.fill"
                        : "line.3.horizontal.decrease.circle",
                )
            }
            // In the label as well: iOS 27 doesn't pass a toolbar button's value on.
            .accessibilityLabel(AtlasFilterText.buttonLabel(count: store.filter.partsOn))
            .accessibilityValue(AtlasFilterText.buttonValue(count: store.filter.partsOn))
            .accessibilityIdentifier("atlasFilterButton")
        }
    }

    // MARK: - What's shown

    /// The filter, with Through time's date as its last when it's out.
    private var shownFilter: AtlasFilter {
        var filter = store.filter
        if let stop = timeline.stop {
            filter.until = stop
        }
        return filter
    }

    private var atlas: some View {
        let filter = shownFilter
        let data = AtlasMapData(
            visited: AtlasLogic.inkedCodes(items: items, entries: entries, filter: filter),
            places: AtlasLogic.places(items: items, filter: filter),
            routes: showsRoutes ? AtlasLogic.routes(trips: trips, filter: filter) : [],
        )
        return ZStack {
            layers(data)
                .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            Headline(text: headline(visited: data.visited.count), isEmpty: data.visited.isEmpty)
                .padding(.top, Spacing.small)
        }
        .overlay(alignment: .topTrailing) {
            AtlasControls(
                showsMap: stage.showing == .map,
                isBusy: stage.isMorphing,
                showsTimeline: timeline.isShown,
                onRoll: { stage.showing == .map ? rollUp(data) : unrollButton() },
                onTimeline: { timeline.isShown ? closeTimeline() : openTimeline() },
            )
            .padding(.top, 60)
            .padding(.trailing, Spacing.medium)
        }
        .overlay(alignment: .bottom) {
            if timeline.isShown {
                timelineCard
                    .padding(.horizontal, Spacing.medium)
                    // Clear of the savour pill and the tab bar.
                    .padding(.bottom, 76)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onChange(of: timeline.index) { old, new in stepped(from: old, to: new) }
        .onChange(of: timelineStep) {
            if timeline.isShown {
                openTimeline()
            }
        }
        .sheet(isPresented: $exportingTimelapse) {
            AtlasTimelapseSheet(
                frames: timelapseFrames, theme: theme, trips: trips.count,
                beat: timelineStep == .month ? 0.45 : 0.9,
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("atlasMap")
        .sheet(item: $sheet) { sheet in
            sheetContent(sheet, data: data)
        }
        .task { stage.reduceMotion = reduceMotion }
        .onAppear(perform: showRequested)
        .onChange(of: request?.pending) { showRequested() }
        .onChange(of: reduceMotion) { _, reduce in stage.reduceMotion = reduce }
    }

    /// The globe, Apple's map, and the morph between them, all filling the screen.
    private func layers(_ data: AtlasMapData) -> some View {
        GeometryReader { proxy in
            ZStack {
                if stage.mountsMap {
                    map(data)
                }
                if stage.showsGlobe {
                    globe(data)
                }
                if let morph = stage.morph, let scene = stage.scene, let outlines = stage.outlines {
                    AtlasMorphLayer(
                        scene: scene,
                        outlines: outlines,
                        backdrop: AnyShapeStyle(theme.backdrop),
                        morph: morph,
                    )
                    .opacity(stage.morphOpacity)
                }
            }
            .onAppear {
                size = proxy.size
                stage.frameMapIfNeeded(size: proxy.size)
            }
            .onChange(of: proxy.size) { _, new in size = new }
        }
    }

    private func map(_ data: AtlasMapData) -> some View {
        AtlasMapView(
            stage: stage,
            visited: data.visited,
            places: data.places,
            routes: data.routes,
            satellite: satellite,
            // Added once the map has taken over from an unroll, and kept through a roll-up:
            // taking them off mid-morph stalls it.
            showsPins: stage.showing == .map && stage.morph?.direction != .unroll,
            isClose: (region?.latitudeSpan ?? 180) < 3,
            region: $region,
            onCountry: { sheet = .country($0) },
            onPlace: { sheet = .place($0) },
        )
        .equatable()
        .allowsHitTesting(stage.showing == .map && !stage.isMorphing)
        .accessibilityHidden(stage.showing != .map)
    }

    private func globe(_ data: AtlasMapData) -> some View {
        AtlasGlobe(
            visited: data.visited,
            places: data.places,
            routes: data.routes,
            theme: theme,
            camera: stage.globeCamera,
            zoom: stage.globeZoom,
            focus: timeline.focus,
            blooms: timeline.blooms,
            arrivals: timeline.arrivals,
            unrollRequests: unrollRequests,
            onCountry: { sheet = .country($0) },
            onPlace: { sheet = .place($0) },
            onUnroll: { camera, zoom, progress in unroll(camera: camera, zoom: zoom, from: progress, data: data) },
        )
        .id(stage.globeID)
        .transition(.opacity)
    }

    private func headline(visited count: Int) -> String {
        // Through time shows its date large; the headline just counts.
        if timeline.isShown {
            return count == 0 ? "No countries yet" : AtlasLogic.headline(visited: count)
        }
        return AtlasLogic.headline(visited: count, isFiltered: store.filter.isActive)
    }

    @ViewBuilder
    private func sheetContent(_ sheet: AtlasSheet, data: AtlasMapData) -> some View {
        switch sheet {
        case let .country(code):
            AtlasCountrySheet(code: code, isVisited: data.visited.contains(code), filter: store.filter)
                .presentationDetents([.medium, .large])
                .environment(\.showsAtlasLink, false)
        case .filters:
            AtlasFilterSheet(store: store)
                .presentationDetents([.medium, .large])
        case let .place(id):
            AtlasPinCard(itemID: id)
                .presentationDetents([.medium, .large])
                .environment(\.showsAtlasLink, false)
        case .poster:
            AtlasPosterSheet(poster: AtlasPosterView(
                visited: data.visited,
                places: data.places,
                routes: data.routes,
                trips: trips.count,
                theme: theme,
            ))
        }
    }

    // MARK: - Rolling and unrolling

    private func scene(_ data: AtlasMapData) -> (GlobeCamera, Double, AtlasFlatFrame) -> AtlasMorphScene {
        let colours = theme.colours
        let ring = theme.isDark ? Color.black.opacity(0.6) : Color.white
        let size = size
        return { camera, radius, flat in
            AtlasMorphScene(
                camera: camera,
                radius: radius,
                flat: flat,
                colours: colours,
                visited: data.visited,
                places: data.places,
                routes: data.routes,
                placeSize: AtlasGlobe.placeSize(zoom: radius / AtlasGlobe.radius(fitting: size)),
                ringColour: ring,
            )
        }
    }

    /// A place asked for from elsewhere (a thing's page): Apple's map at street level on it, with
    /// its card up. Through time is put away first: the place might not be there yet.
    private func showRequested() {
        guard let place = request?.take() else { return }
        if timeline.isShown {
            closeTimeline()
        }
        stage.show(place.point)
        sheet = .place(place.itemID)
    }

    /// The Unroll button: the globe knows where it faces, so it's asked to unroll itself.
    private func unrollButton() {
        unrollRequests += 1
    }

    private func unroll(camera: GlobeCamera, zoom: Double, from progress: Double, data: AtlasMapData) {
        stage.unroll(camera: camera, zoom: zoom, from: progress, size: size, scene: scene(data))
        if let rect = stage.visibleRect {
            region = AtlasRegion(MKCoordinateRegion(rect))
        }
    }

    private func rollUp(_ data: AtlasMapData) {
        stage.rollUp(size: size, scene: scene(data))
    }
}

// MARK: - Through time

extension AtlasScreen {
    /// The end of each month (or year) from your first entry to now (#338).
    private var timelineStops: [Date] {
        let first = entries.map(\.date).min() ?? .now
        return TimelineStops.stops(from: first, to: .now, step: timelineStep)
    }

    /// Each stop as a frame for the video (#338).
    private var timelapseFrames: [AtlasTimelapse.Frame] {
        timeline.history.stops.indices.map { index in
            var filter = store.filter
            filter.until = timeline.history.stops[index]
            return AtlasTimelapse.Frame(
                visited: timeline.history.visited[index],
                places: AtlasLogic.places(items: items, filter: filter),
                label: TimelineStops.label(timeline.history.stops[index], step: timelineStep),
            )
        }
    }

    private var timelineCard: some View {
        AtlasTimeline(
            stops: timeline.history.stops,
            index: $timeline.index,
            step: $timelineStep,
            news: timeline.news,
            isPlaying: playing != nil,
            onPlay: play,
            onPause: pause,
            onExport: {
                pause()
                exportingTimelapse = true
            },
            onClose: closeTimeline,
        )
    }

    /// Opens Through time at your first month and plays it.
    private func openTimeline() {
        pause()
        timeline.history = AtlasHistory.build(stops: timelineStops, items: items, entries: entries, filter: store.filter)
        timeline.blooms = [:]
        timeline.arrivals = [:]
        timeline.index = 0
        withAnimation(.snappy) { timeline.isShown = true }
        play()
    }

    private func closeTimeline() {
        pause()
        withAnimation(.snappy) {
            timeline.isShown = false
            timeline.index = nil
        }
        timeline.blooms = [:]
        timeline.arrivals = [:]
    }

    /// Steps on to now: a beat for each step that brought something, a blink for the rest.
    private func play() {
        pause()
        let last = timeline.history.stops.count - 1
        guard last >= 0 else { return }
        if (timeline.index ?? last) >= last {
            timeline.index = 0
        }
        playing = Task { @MainActor in
            var index = timeline.index ?? 0
            while index < last {
                let news = timeline.history.news(at: index)
                try? await Task.sleep(for: news.isEmpty || reduceMotion ? timelineStep.quietBeat : timelineStep.beat)
                guard !Task.isCancelled else { return }
                index += 1
                timeline.index = index
            }
            playing = nil
        }
    }

    private func pause() {
        playing?.cancel()
        playing = nil
    }

    /// A step forward blooms what's new and turns the globe to it; backwards just shows less.
    private func stepped(from old: Int?, to new: Int?) {
        guard timeline.isShown, let new else { return }
        let previous = old ?? -1
        guard new > previous, new - previous <= 3 else { return }
        var countries: [String] = []
        var places: [UUID] = []
        for index in (previous + 1) ... new {
            let news = timeline.history.news(at: index)
            countries += news.countries
            places += news.places
        }
        let now = Date.now
        // Only this step's effects are kept.
        timeline.blooms = Dictionary(uniqueKeysWithValues: countries.map { ($0, now) })
        timeline.arrivals = Dictionary(places.map { ($0, now) }, uniquingKeysWith: { first, _ in first })
        if let focus = timeline.history.focus(for: AtlasNews(countries: countries, places: places)) {
            timeline.focus = focus
        }
    }
}

/// Through time's state (#338): whether it's out, where it is, what it holds at each stop, and
/// what's blooming now.
struct AtlasTimelineState {
    var isShown = false
    var index: Int?
    var history = AtlasHistory.empty
    var blooms: [String: Date] = [:]
    var arrivals: [UUID: Date] = [:]
    var focus: GlobeCamera?

    /// The date the Atlas is shown up to, while Through time is out.
    var stop: Date? {
        guard isShown, let index, history.stops.indices.contains(index) else { return nil }
        return history.stops[index]
    }

    var news: AtlasNews {
        guard let index else { return AtlasNews(countries: [], places: []) }
        return history.news(at: index)
    }
}

/// What Apple's map draws.
struct AtlasMapData {
    let visited: Set<String>
    let places: [AtlasPlace]
    let routes: [AtlasRoute]
}

/// What a tap on the map opens: a country's entries, or one place's card.
enum AtlasSheet: Identifiable, Equatable {
    case country(String)
    case place(UUID)
    case filters
    /// The globe poster (#322).
    case poster

    var id: String {
        switch self {
        case .filters: "filters"
        case .poster: "poster"
        case let .country(code): "country-\(code)"
        case let .place(id): "place-\(id.uuidString)"
        }
    }
}

/// How much of the world is inked, on glass over the top of the map.
private struct Headline: View {
    let text: String
    let isEmpty: Bool

    var body: some View {
        Text(text)
            .font(.system(.title3, design: .serif, weight: .semibold))
            .foregroundStyle(isEmpty ? Palette.textSecondary.color : Palette.brand.color)
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, Spacing.small)
            .glassEffect(.regular, in: Capsule())
            .contentTransition(.numericText())
            .accessibilityIdentifier("atlasHeadline")
    }
}
