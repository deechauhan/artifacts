import DesignSystem
import MapKit
import Model
import SwiftUI

extension EnvironmentValues {
    /// Whether a place can send you to the Atlas: not from a card already on the Atlas.
    @Entry var showsAtlasLink = true
}

/// Where a thing is (a café, a restaurant, the cinema a film was seen at), on a thing's page: a
/// small still map with its pin and address. Tap it to see it on the Atlas among everything else;
/// Directions opens Apple Maps.
struct ItemPlaceCard: View {
    let item: Item
    @Environment(AtlasRequest.self) private var request: AtlasRequest?
    @Environment(\.showsAtlasLink) private var showsAtlasLink
    @Environment(\.openURL) private var openURL

    private var coordinate: CLLocationCoordinate2D? {
        guard item.collection?.kind != .countries, let latitude = item.latitude, let longitude = item.longitude
        else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var body: some View {
        if let coordinate {
            VStack(alignment: .leading, spacing: Spacing.small) {
                map(at: coordinate)
                Label(item.placeAddress ?? "Pinned on the map", systemImage: "mappin")
                    .typeToken(.caption)
                    .foregroundStyle(Palette.textSecondary.color)
                    .fixedSize(horizontal: false, vertical: true)
                // Side by side, or one above the other when the text is large.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.large) { actions(to: coordinate) }
                    VStack(alignment: .leading, spacing: 0) { actions(to: coordinate) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("itemPlace")
        }
    }

    private func map(at coordinate: CLLocationCoordinate2D) -> some View {
        Map(
            initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 900, longitudinalMeters: 900)),
            interactionModes: [],
        ) {
            Annotation(item.name, coordinate: coordinate) {
                AtlasPinView(item: item)
            }
            .annotationTitles(.hidden)
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .frame(height: 150)
        .clipShape(RoundedRectangle(cornerRadius: Radius.medium))
        .contentShape(Rectangle())
        .onTapGesture {
            if showsAtlasLink {
                request?.show(item)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Map of where \(item.name) is")
        .accessibilityAddTraits(showsAtlasLink ? .isButton : [])
        .accessibilityHint(showsAtlasLink ? "Shows it on the Atlas" : "")
        .accessibilityIdentifier("itemPlaceMap")
    }

    /// Show on the Atlas (not from the Atlas itself) and Directions, each a full-size target.
    @ViewBuilder
    private func actions(to coordinate: CLLocationCoordinate2D) -> some View {
        if showsAtlasLink, request != nil {
            Button {
                request?.show(item)
            } label: {
                Label("Show on the Atlas", systemImage: "map")
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("itemShowOnAtlas")
        }
        Button {
            openDirections(to: coordinate)
        } label: {
            Label("Directions", systemImage: "arrow.triangle.turn.up.right.circle")
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("itemDirections")
    }

    /// Apple Maps, with directions to it.
    private func openDirections(to coordinate: CLLocationCoordinate2D) {
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [
            URLQueryItem(name: "daddr", value: "\(coordinate.latitude),\(coordinate.longitude)"),
            URLQueryItem(name: "q", value: item.name),
        ]
        if let url = components?.url {
            openURL(url)
        }
    }
}
