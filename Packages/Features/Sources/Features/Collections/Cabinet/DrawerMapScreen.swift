import DesignSystem
import MapKit
import Model
import SwiftUI

/// A drawer on the map: every keepsake in it that has a place (a café, a restaurant, the cinema a
/// film was seen at), pinned in the drawer's ink. Tap a pin for its card, and the card to open it.
struct DrawerMapScreen: View {
    let collection: ExperienceCollection
    @State private var selected: Item?
    @State private var opened: Item?
    /// Framed on all of them when the map opens.
    @State private var position: MapCameraPosition

    init(collection: ExperienceCollection) {
        self.collection = collection
        _position = State(initialValue: Self.framing(Self.placed(in: collection)))
    }

    /// Room round every place, however far apart they are (a lone place gets a street's worth).
    static func framing(_ items: [Item]) -> MapCameraPosition {
        let points = items.compactMap { item -> MKMapPoint? in
            guard let latitude = item.latitude, let longitude = item.longitude else { return nil }
            return MKMapPoint(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
        }
        guard let first = points.first else { return .automatic }
        var rect = MKMapRect(origin: first, size: MKMapSize(width: 0, height: 0))
        for point in points.dropFirst() {
            rect = rect.union(MKMapRect(origin: point, size: MKMapSize(width: 0, height: 0)))
        }
        // At least about a kilometre across, with a fifth more round the edge for the pins.
        let least = MKMapPointsPerMeterAtLatitude(first.coordinate.latitude) * 1000
        let width = max(rect.width, least)
        let height = max(rect.height, least)
        rect = MKMapRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
        return .rect(rect.insetBy(dx: -width * 0.2, dy: -height * 0.2))
    }

    /// The drawer's things that have a place.
    static func placed(in collection: ExperienceCollection) -> [Item] {
        (collection.items ?? []).filter { $0.latitude != nil && $0.longitude != nil && !$0.isDeleted }
    }

    var body: some View {
        let items = Self.placed(in: collection)
        Map(position: $position) {
            ForEach(items) { item in
                if let latitude = item.latitude, let longitude = item.longitude {
                    Annotation(item.name, coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)) {
                        Button {
                            withAnimation(.snappy) { selected = item }
                        } label: {
                            AtlasPinView(item: item)
                                .scaleEffect(selected?.id == item.id ? 1.25 : 1)
                        }
                        .buttonStyle(.plain)
                    }
                    .annotationTitles(selected?.id == item.id ? .visible : .hidden)
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControls { MapUserLocationButton() }
        // On the map itself: on the screen it would hide the card's own identifier.
        .accessibilityIdentifier("drawerMap")
        .overlay(alignment: .bottom) {
            if let selected {
                card(selected)
                    .padding(.horizontal, Spacing.large)
                    // Clear of the savour pill and the tab bar.
                    .padding(.bottom, 84)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .navigationTitle("\(collection.name) on the map")
        .navigationBarTitleDisplayModeInline()
        .navigationDestination(item: $opened) { item in
            ItemDetailScreen(item: item)
        }
    }

    private func card(_ item: Item) -> some View {
        Button {
            opened = item
        } label: {
            HStack(spacing: Spacing.medium) {
                AtlasPinView(item: item)
                    .allowsHitTesting(false)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(item.name)
                        .typeToken(.headline)
                        .foregroundStyle(Palette.textPrimary.color)
                    Text(AtlasLogic.visitLine(entryDates: (item.entries ?? []).map(\.date)))
                        .typeToken(.caption)
                        .foregroundStyle(Palette.textSecondary.color)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .foregroundStyle(Palette.textSecondary.color)
                    .accessibilityHidden(true)
            }
            .padding(Spacing.medium)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.large))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens its page")
        .accessibilityIdentifier("drawerMapCard")
    }
}
