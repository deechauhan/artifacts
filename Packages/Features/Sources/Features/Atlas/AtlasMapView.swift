import CoreLocation
import DesignSystem
import Geo
import MapKit
import SwiftUI

/// The Atlas unrolled (#307, #339): Apple's map, kept flat (at a world view Apple's realistic
/// elevation draws its own globe, which made unrolling roll straight back up), with the
/// countries you've been to in ink, trips as dotted lines and every place pinned.
struct AtlasMapView: View, @MainActor Equatable {
    @Bindable var stage: AtlasStage
    let visited: Set<String>
    let places: [AtlasPlace]
    let routes: [AtlasRoute]
    let satellite: Bool
    /// Pins only once the map is really showing: while it waits under a morph they'd only cost frames.
    let showsPins: Bool
    /// Close in (a city or nearer), the country's ink is only a tint, so the streets show.
    var isClose = false
    @Binding var region: AtlasRegion?
    let onCountry: (String) -> Void
    let onPlace: (UUID) -> Void

    @Environment(\.colorScheme) private var scheme
    private let catalog = CountryCatalog.shared

    /// Only what the map draws counts: a change anywhere else on the Atlas (the morph, a sheet)
    /// leaves the map alone, rather than having it lay all its ink again.
    static func == (lhs: AtlasMapView, rhs: AtlasMapView) -> Bool {
        lhs.stage === rhs.stage && lhs.visited == rhs.visited && lhs.places == rhs.places
            && lhs.routes == rhs.routes && lhs.satellite == rhs.satellite && lhs.showsPins == rhs.showsPins
            && lhs.isClose == rhs.isClose
    }

    /// The ink, worked out once for light or dark: a colour that follows the appearance is
    /// worked out again by every overlay, every time.
    private var ink: Color {
        let rgb = scheme == .dark ? Palette.brand.dark : Palette.brand.light
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    var body: some View {
        MapReader { proxy in
            Map(position: $stage.position, interactionModes: [.pan, .zoom]) {
                let ink = ink
                ForEach(visited.sorted(), id: \.self) { code in
                    if let country = catalog.country(code: code) {
                        ForEach(Array(AtlasRingCache.rings(of: country).enumerated()), id: \.offset) { _, ring in
                            MapPolygon(coordinates: ring)
                                .foregroundStyle(ink.opacity(isClose ? 0.1 : 0.55))
                                .stroke(ink, lineWidth: 1)
                        }
                    }
                }
                ForEach(routes) { route in
                    MapPolyline(coordinates: route.coordinates, contourStyle: .geodesic)
                        .stroke(route.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 7]))
                }
                if showsPins {
                    ForEach(clusters) { cluster in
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
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                region = AtlasRegion(context.region)
                stage.visibleRect = context.rect
            }
            .mapStyle(
                satellite
                    ? .hybrid(elevation: .flat, pointsOfInterest: .excludingAll)
                    : .standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll),
            )
            .onTapGesture(coordinateSpace: .local) { point in
                guard let coordinate = proxy.convert(point, from: .local),
                      let country = AtlasLogic.country(at: coordinate, in: catalog)
                else { return }
                onCountry(country.code)
            }
        }
    }

    /// The places on the map, grouped where they crowd together.
    private var clusters: [AtlasCluster] {
        AtlasLogic.clusters(
            places,
            in: region ?? AtlasRegion(centreLatitude: 25, centreLongitude: 10, latitudeSpan: 110, longitudeSpan: 200),
        )
    }

    /// A single place opens its card; a cluster zooms in to show what's in it.
    private func open(_ cluster: AtlasCluster) {
        if cluster.isSingle {
            onPlace(cluster.places[0].id)
        } else {
            withAnimation { stage.position = .region(cluster.region) }
        }
    }
}
