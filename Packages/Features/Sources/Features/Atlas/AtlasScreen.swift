import CoreLocation
import DesignSystem
import Geo
import MapKit
import Model
import SwiftData
import SwiftUI

/// The Atlas (#49, #307): everything you've savoured in one view. Every country you've been to
/// washed in ink and every place pinned in its collection's colour, on a big ink globe to roll
/// (in a choice of colours), Apple's map, or its satellite imagery. Tap a country to see what
/// you've savoured there, a pin for that place. The ink is drawn from the bundled outlines, so
/// it's there offline.
struct AtlasScreen: View {
    @AppStorage(AtlasStyle.storageKey) private var style = AtlasStyle.globe
    @AppStorage(AtlasTheme.storageKey) private var theme = AtlasTheme.night
    /// Whether the flat map was satellite when it was last rolled up (#339).
    @AppStorage("atlas.satellite") private var satelliteWasOn = false
    @Query private var items: [Item]
    @Query private var entries: [Entry]
    @Query private var trips: [Trip]
    @AppStorage(AtlasLogic.routesKey) private var showsRoutes = true
    @State private var store = AtlasFilterStore.shared
    @State private var sheet: AtlasSheet?
    /// Through the years (#320): the year the Atlas is shown up to, while the slider's out.
    @State private var throughIndex: Int?
    @State private var showsTimeline = false
    @AppStorage(TimelineStep.storageKey) private var timelineStep = TimelineStep.month
    @State private var exportingTimelapse = false

    /// The filter, with the slider's year as its last when it's out.
    private var shownFilter: AtlasFilter {
        var filter = store.filter
        if showsTimeline, let throughIndex, timelineStops.indices.contains(throughIndex) {
            filter.until = timelineStops[throughIndex]
        }
        return filter
    }

    /// The end of each month (or year) from your first entry to now (#338).
    private var timelineStops: [Date] {
        let first = entries.map(\.date).min() ?? .now
        return TimelineStops.stops(from: first, to: .now, step: timelineStep)
    }

    /// The date the slider is on, in words.
    private var timelineLabel: String? {
        guard showsTimeline, let throughIndex, timelineStops.indices.contains(throughIndex) else { return nil }
        return TimelineStops.label(timelineStops[throughIndex], step: timelineStep)
    }

    /// Each stop as a frame for the video (#338).
    private var timelapseFrames: [AtlasTimelapse.Frame] {
        timelineStops.map { stop in
            var filter = store.filter
            filter.until = stop
            return AtlasTimelapse.Frame(
                visited: AtlasLogic.inkedCodes(items: items, entries: entries, filter: filter),
                places: AtlasLogic.places(items: items, filter: filter),
                label: TimelineStops.label(stop, step: timelineStep),
            )
        }
    }

    /// What the map shows now, for grouping the pins.
    @State private var region: AtlasRegion?
    @State private var position = MapCameraPosition.region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 25, longitude: 10),
            span: MKCoordinateSpan(latitudeDelta: 110, longitudeDelta: 200),
        ),
    )

    private let catalog = CountryCatalog.shared

    /// The countries to ink: the stamped ones, or those the filtered entries were made in.
    private var visited: Set<String> {
        AtlasLogic.inkedCodes(items: items, entries: entries, filter: shownFilter)
    }

    /// The trips to draw as routes, when they're on (#321).
    private var routes: [AtlasRoute] {
        showsRoutes ? AtlasLogic.routes(trips: trips, filter: shownFilter) : []
    }

    /// Every place to pin, at every zoom.
    private var places: [AtlasPlace] {
        AtlasLogic.places(items: items, filter: shownFilter)
    }

    /// The places on the map, grouped where they crowd together.
    private func clusters(of places: [AtlasPlace]) -> [AtlasCluster] {
        AtlasLogic.clusters(
            places,
            in: region ?? AtlasRegion(centreLatitude: 25, centreLongitude: 10, latitudeSpan: 110, longitudeSpan: 200),
        )
    }

    var body: some View {
        NavigationStack {
            atlas
                .navigationTitle("Atlas")
                .navigationBarTitleDisplayModeInline()
                .toolbar {
                    ToolbarItem(placement: .topBarLeadingCompat) {
                        styleMenu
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
        }
    }

    /// Unroll or roll up, satellite, the globe's colours, routes and through time.
    private var styleMenu: some View {
        Menu {
            // The globe and the map are one: unroll one, roll the other up (#339).
            if style == .globe {
                Button("Unroll into the map", systemImage: "map") { unrollToMap() }
            } else {
                Button("Roll up into the globe", systemImage: "globe.europe.africa.fill") { rollUp() }
                Toggle("Satellite", systemImage: "mountain.2", isOn: Binding(
                    get: { style == .satellite },
                    set: { style = $0 ? .satellite : .map },
                ))
                .accessibilityIdentifier("atlasSatelliteToggle")
            }
            Toggle("Trip routes", systemImage: "point.topleft.down.to.point.bottomright.curvepath", isOn: $showsRoutes)
                .accessibilityIdentifier("atlasRoutesToggle")
            Toggle("Through time", systemImage: "clock.arrow.circlepath", isOn: Binding(
                get: { showsTimeline },
                set: { isOn in
                    withAnimation { showsTimeline = isOn }
                    throughIndex = isOn ? 0 : nil
                },
            ))
            .accessibilityIdentifier("atlasTimelineToggle")
            if style == .globe {
                Picker("Colours", selection: $theme) {
                    ForEach(AtlasTheme.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                }
            }
        } label: {
            Label("Style", systemImage: style.symbol)
        }
        .accessibilityValue(style == .globe ? "\(style.title), \(theme.title)" : style.title)
        .accessibilityIdentifier("atlasStyleMenu")
    }

    private var atlas: some View {
        let visited = visited
        return Group {
            if style == .globe {
                AtlasGlobe(
                    visited: visited,
                    places: places,
                    routes: routes,
                    theme: theme,
                    onCountry: { sheet = .country($0) },
                    onPlace: { sheet = .place($0) },
                    onUnrolled: unrollToMap,
                )
                .transition(.opacity)
            } else {
                map(visited: visited)
                    .transition(.opacity)
                    .overlay(alignment: .topTrailing) {
                        GlobeButton(title: "Roll up", systemImage: "globe.europe.africa.fill", identifier: "atlasRollUp") {
                            rollUp()
                        }
                        .accessibilityHint("Rolls the map back up into the globe")
                        .padding(.top, 56)
                        .padding(.trailing, Spacing.small)
                    }
            }
        }
        .overlay(alignment: .top) {
            Headline(
                text: AtlasLogic.headline(
                    visited: visited.count,
                    isFiltered: shownFilter.isActive,
                    through: timelineLabel,
                ),
                isEmpty: visited.isEmpty,
            )
            .padding(.top, Spacing.small)
        }
        .overlay(alignment: .bottom) {
            if showsTimeline {
                AtlasTimeline(stops: timelineStops, index: $throughIndex, step: $timelineStep) {
                    exportingTimelapse = true
                }
                .padding(.horizontal, Spacing.large)
                // Clear of the savour pill and the tab bar.
                .padding(.bottom, 76)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onChange(of: timelineStep) {
            if showsTimeline {
                throughIndex = 0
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
            switch sheet {
            case let .country(code):
                AtlasCountrySheet(code: code, isVisited: visited.contains(code), filter: store.filter)
                    .presentationDetents([.medium, .large])
            case .filters:
                AtlasFilterSheet(store: store)
                    .presentationDetents([.medium, .large])
            case let .place(id):
                AtlasPinCard(itemID: id)
                    .presentationDetents([.medium, .large])
            case .poster:
                AtlasPosterSheet(poster: AtlasPosterView(
                    visited: visited,
                    places: places,
                    routes: routes,
                    trips: trips.count,
                    theme: theme,
                ))
            }
        }
    }

    private func map(visited: Set<String>) -> some View {
        MapReader { proxy in
            Map(position: $position, interactionModes: [.pan, .zoom]) {
                ForEach(visited.sorted(), id: \.self) { code in
                    if let country = catalog.country(code: code) {
                        ForEach(Array(AtlasRingCache.rings(of: country).enumerated()), id: \.offset) { _, ring in
                            MapPolygon(coordinates: ring)
                                .foregroundStyle(Palette.brand.color.opacity(0.55))
                                .stroke(Palette.brand.color, lineWidth: 1)
                        }
                    }
                }
                ForEach(routes) { route in
                    MapPolyline(coordinates: route.coordinates, contourStyle: .geodesic)
                        .stroke(route.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 7]))
                }
                ForEach(clusters(of: places)) { cluster in
                    Annotation(
                        cluster.isSingle ? cluster.places[0].name : "\(cluster.places.count) places",
                        coordinate: CLLocationCoordinate2D(latitude: cluster.latitude, longitude: cluster.longitude),
                    ) {
                        Button {
                            open(cluster)
                        } label: {
                            // Your own photos, fanned; the collection's icon or a numbered
                            // bubble where there are none (#50).
                            AtlasPhotoStack(cluster: cluster)
                        }
                        .buttonStyle(.plain)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                region = AtlasRegion(context.region)
            }
            .mapStyle(
                style == .satellite
                    ? .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll)
                    : .standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll),
            )
            .onTapGesture(coordinateSpace: .local) { point in
                guard let coordinate = proxy.convert(point, from: .local),
                      let country = AtlasLogic.country(at: coordinate, in: catalog)
                else { return }
                sheet = .country(country.code)
            }
        }
    }

    /// The flat map, as you last had it (satellite or not).
    private func unrollToMap() {
        withAnimation(.easeInOut(duration: 0.35)) { style = satelliteWasOn ? .satellite : .map }
    }

    private func rollUp() {
        satelliteWasOn = style == .satellite
        withAnimation(.easeInOut(duration: 0.35)) { style = .globe }
    }

    /// A single place opens its card; a cluster zooms in to show what's in it.
    private func open(_ cluster: AtlasCluster) {
        if cluster.isSingle {
            sheet = .place(cluster.places[0].id)
        } else {
            withAnimation { position = .region(cluster.region) }
        }
    }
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
