import DesignSystem
import Model
import Storage
import SwiftData
import SwiftUI

/// Places on the Atlas maps as your own photos (#50): a bubble of places becomes a little fan of
/// their pictures (−6°, +6°, 0°, front last) with a saffron count tag, and a single place its own
/// photo, so the map reads as a collage of where you've been. A place without a photo falls back to
/// its collection's icon; a bubble with none, to the numbered bubble.
struct AtlasPhotoStack: View {
    let cluster: AtlasCluster
    @Environment(\.modelContext) private var context
    @State private var photos: [Image] = []

    static let side: CGFloat = 40

    var body: some View {
        Group {
            if photos.isEmpty {
                if cluster.isSingle {
                    AtlasPinView(place: cluster.places[0])
                } else {
                    AtlasClusterView(cluster: cluster)
                }
            } else {
                stack
            }
        }
        .task(id: cluster.id) {
            photos = AtlasThumbnails.images(for: cluster.places.map(\.id), in: context, limit: 3)
        }
    }

    private var stack: some View {
        ZStack(alignment: .topTrailing) {
            ZStack {
                ForEach(Array(photos.enumerated()), id: \.offset) { index, photo in
                    photo
                        .resizable()
                        .scaledToFill()
                        .frame(width: Self.side, height: Self.side)
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                        .padding(3)
                        .background(Palette.keepsakePaper.color, in: RoundedRectangle(cornerRadius: 3))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(cluster.ink.opacity(0.9), lineWidth: 1.5))
                        .shadow(color: Palette.textPrimary.color.opacity(0.3), radius: 2, y: 1)
                        .rotationEffect(.degrees(AtlasThumbnails.fan(count: photos.count)[index]))
                }
            }
            .padding(6)
            if !cluster.isSingle {
                Text(cluster.places.count > 999 ? "999+" : "\(cluster.places.count)")
                    .font(.system(.caption, design: .serif, weight: .bold).monospacedDigit())
                    .foregroundStyle(Palette.onSaffron.color)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Palette.saffron.color, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white, lineWidth: 1))
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cluster.isSingle ? cluster.places[0].name : "\(cluster.places.count) places")
        .accessibilityHint(cluster.isSingle ? "Shows this place" : "Zooms in to show them")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(cluster.isSingle ? "atlasPin" : "atlasCluster")
    }
}

/// The places' pictures, read from their cover photos once and kept, by photo, so a stack
/// redraws without decoding again (#50). A changed cover is a different photo, so it's read anew.
@MainActor
enum AtlasThumbnails {
    private static var pictures: [UUID: Image] = [:]
    /// How many places to look through for pictures before settling for fewer.
    static let lookLimit = 12

    /// Up to `limit` pictures of the places with these ids, the first that have photos.
    static func images(for ids: [UUID], in context: ModelContext, limit: Int) -> [Image] {
        let repository = Repository(context: context)
        var found: [Image] = []
        for id in ids.prefix(lookLimit) {
            guard found.count < limit else { break }
            var descriptor = FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            guard let item = try? context.fetch(descriptor).first,
                  let photo = repository.coverPhoto(of: item)
            else { continue }
            if let known = pictures[photo.id] {
                found.append(known)
            } else if let data = photo.thumbnailData {
                let picture = PhotoThumbnail(id: photo.id.uuidString, data: data).image
                pictures[photo.id] = picture
                found.append(picture)
            }
        }
        return found
    }

    /// The fan's tilts, back to front: the front picture sits straight.
    static func fan(count: Int) -> [Double] {
        switch count {
        case 0: []
        case 1: [0]
        case 2: [-6, 0]
        default: [-6, 6, 0]
        }
    }

    /// Delete all data: forget every picture.
    static func forget() {
        pictures = [:]
    }
}
