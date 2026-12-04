import DesignSystem
import Model
import Sources
import Storage
import SwiftUI

/// What to look a thing's picture up by (#282): a country's code, an airline's, a film's Wikidata
/// id, or a city's name. Cafés, restaurants and your own collections have none: their pictures
/// are your photos.
enum PictureLookup {
    static func query(for item: Item) -> PictureQuery? {
        let reference = item.externalRef ?? ""
        switch item.collection?.kind {
        case .countries:
            return item.countryCode.map(PictureQuery.country)
        case .airlines:
            return reference.hasPrefix("iata:") ? .airline(String(reference.dropFirst(5))) : nil
        case .films:
            return reference.hasPrefix("wikidata:") ? .wikidata(String(reference.dropFirst(9))) : nil
        case .cities:
            return item.name.isEmpty ? nil : .city(item.name)
        default:
            return nil
        }
    }
}

/// Pictures for a thing from Wikimedia Commons (#282), fetched only now, when asked: tap one to
/// keep it, with its credit. Free for a paid app to use, as long as it's credited.
struct PictureFinderSheet: View {
    let item: Item
    let query: PictureQuery
    @Environment(\.pictureFinder) private var finder
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var pictures: [WikiPicture] = []
    @State private var previews: [String: Data] = [:]
    @State private var state = LoadState.loading
    @State private var keeping: String?

    enum LoadState {
        case loading, loaded, failed
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    switch state {
                    case .loading:
                        ProgressView("Looking on Wikimedia Commons…")
                    case .failed:
                        Text("Wikimedia Commons couldn't be reached. Try again when you're online.")
                            .foregroundStyle(Palette.textSecondary.color)
                    case .loaded where pictures.isEmpty:
                        Text("Wikimedia Commons has no picture of \(item.name).")
                            .foregroundStyle(Palette.textSecondary.color)
                    case .loaded:
                        ForEach(pictures) { picture in
                            Button {
                                keep(picture)
                            } label: {
                                HStack(spacing: Spacing.medium) {
                                    Group {
                                        if let data = previews[picture.id] {
                                            PhotoThumbnail(id: picture.id, data: data).image
                                                .resizable()
                                                .scaledToFit()
                                        } else {
                                            ProgressView()
                                        }
                                    }
                                    .frame(width: 84, height: 84)
                                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                                        Text(picture.role.rawValue.capitalized)
                                            .typeToken(.headline)
                                            .foregroundStyle(Palette.textPrimary.color)
                                        Text(picture.credit)
                                            .typeToken(.caption)
                                            .foregroundStyle(Palette.textSecondary.color)
                                    }
                                    if keeping == picture.id {
                                        ProgressView()
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(keeping != nil)
                            .accessibilityIdentifier("pictureChoice")
                        }
                    }
                } footer: {
                    Text(
                        """
                        Pictures from Wikimedia Commons, credited as their licences ask. Only \
                        \(item.name)'s name or code is sent to look them up.
                        """,
                    )
                }
            }
            .navigationTitle("A picture for \(item.name)")
            .navigationBarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        do {
            pictures = try await finder.pictures(for: query)
            state = .loaded
            for picture in pictures {
                previews[picture.id] = try? await finder.download(picture)
            }
        } catch {
            state = .failed
        }
    }

    private func keep(_ picture: WikiPicture) {
        keeping = picture.id
        Task { @MainActor in
            let data: Data? = if let preview = previews[picture.id] {
                preview
            } else {
                try? await finder.download(picture)
            }
            // Kept at polaroid size, like a photo's thumbnail.
            if let data {
                let small = (try? PhotoProcessor.process(data))?.thumbnailData ?? data
                try? Repository(context: context).setPicture(small, credit: picture.credit, source: picture.page, for: item)
            }
            keeping = nil
            dismiss()
        }
    }
}

/// On a thing's page (#282), when it has no photo of its own: a picture kept from Wikimedia
/// Commons and its credit (tap for its page, or remove it), or Find a picture.
struct ThingPictureRow: View {
    let item: Item
    let hasOwnPhotos: Bool
    @Environment(\.modelContext) private var context
    @State private var isFinding = false

    var body: some View {
        if !hasOwnPhotos, !item.isDeleted, item.modelContext != nil {
            if let credit = item.pictureCredit {
                HStack(spacing: Spacing.small) {
                    if let source = item.pictureSource {
                        Link(destination: source) {
                            Label(credit, systemImage: "c.circle")
                                .typeToken(.caption)
                                .foregroundStyle(Palette.textSecondary.color)
                                .multilineTextAlignment(.leading)
                        }
                        .accessibilityIdentifier("pictureCredit")
                    }
                    Spacer(minLength: 0)
                    Button("Remove", role: .destructive) {
                        try? Repository(context: context).removePicture(from: item)
                    }
                    .typeToken(.caption)
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove the picture")
                }
            } else if let query = PictureLookup.query(for: item) {
                Button {
                    isFinding = true
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                        Image(systemName: "photo.badge.plus")
                            .accessibilityHidden(true)
                        Text("Find a picture")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(minHeight: 44)
                }
                .typeToken(.callout)
                .buttonStyle(.borderless)
                .tint(Palette.brand.color)
                .accessibilityIdentifier("findPicture")
                .sheet(isPresented: $isFinding) {
                    PictureFinderSheet(item: item, query: query)
                }
            }
        }
    }
}
