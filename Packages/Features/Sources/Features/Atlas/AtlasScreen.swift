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
    @Query private var items: [Item]
    @Query private var entries: [Entry]
    @Query private var trips: [Trip]
    @AppStorage(AtlasLogic.routesKey) private var showsRoutes = true
    @State private var store = AtlasFilterStore.shared
    @State private var sheet: AtlasSheet?
    /// Through the years (#320): the year the Atlas is shown up to, while the slider's out.
    @State private var throughYear: Int?
    @State private var showsTimeline = false

    /// The filter, with the slider's year as its last when it's out.
    private var shownFilter: AtlasFilter {
        var filter = store.filter
        if showsTimeline, let throughYear {
            filter.setToYear(min(filter.toYear ?? throughYear, throughYear))
        }
        return filter
    }

    /// Your first year with an entry to this one.
    private var timelineYears: ClosedRange<Int> {
        let now = Calendar.current.component(.year, from: .now)
        return (AtlasLogic.years(of: entries).last ?? now) ... now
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

    /// Globe, map or satellite, and the globe's colours.
    private var styleMenu: some View {
        Menu {
            Picker("Style", selection: $style) {
                ForEach(AtlasStyle.allCases) { style in
                    Label(style.title, systemImage: style.symbol).tag(style)
                }
            }
            Toggle("Trip routes", systemImage: "point.topleft.down.to.point.bottomright.curvepath", isOn: $showsRoutes)
                .accessibilityIdentifier("atlasRoutesToggle")
            Toggle("Through the years", systemImage: "clock.arrow.circlepath", isOn: Binding(
                get: { showsTimeline },
                set: { isOn in
                    withAnimation { showsTimeline = isOn }
                    throughYear = isOn ? timelineYears.lowerBound : nil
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
                )
            } else {
                map(visited: visited)
            }
        }
        .overlay(alignment: .top) {
            Headline(
                text: AtlasLogic.headline(
                    visited: visited.count,
                    isFiltered: shownFilter.isActive,
                    through: showsTimeline ? throughYear : nil,
                ),
                isEmpty: visited.isEmpty,
            )
            .padding(.top, Spacing.small)
        }
        .overlay(alignment: .bottom) {
            if showsTimeline {
                AtlasTimeline(years: timelineYears, year: $throughYear)
                    .padding(.horizontal, Spacing.large)
                    // Clear of the savour pill and the tab bar.
                    .padding(.bottom, 76)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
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
