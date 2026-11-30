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
                HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                    Label(item.placeAddress ?? "Pinned on the map", systemImage: "mappin")
                        .typeToken(.caption)
                        .foregroundStyle(Palette.textSecondary.color)
                        .lineLimit(2)
                    Spacer(minLength: Spacing.small)
                    Button("Directions", systemImage: "arrow.triangle.turn.up.right.circle") {
                        openDirections(to: coordinate)
                    }
                    .typeToken(.caption)
                    .labelStyle(.titleAndIcon)
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("itemDirections")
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
        .overlay(alignment: .bottomTrailing) {
            if showsAtlasLink, request != nil {
                Label("Show on the Atlas", systemImage: "map")
                    .typeToken(.caption)
                    .foregroundStyle(Palette.brand.color)
                    .padding(.horizontal, Spacing.medium)
                    .padding(.vertical, Spacing.xs)
                    .glassEffect(.regular, in: Capsule())
                    .padding(Spacing.small)
                    .accessibilityHidden(true)
            }
        }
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
