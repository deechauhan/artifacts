import DesignSystem
import Model
import Storage
import SwiftData
import SwiftUI

/// One thing's page: its keepsake, where it ranks or how it landed on average, how often, a strip
/// of every photo, and every entry newest first. Tap an entry for its details; swipe it left (or
/// use Delete in its details, or the VoiceOver action) to delete it, with a few seconds to undo.
/// Reached from an open drawer for now; lifting the front card out of the riffle (#156) will
/// open it too.
struct ItemDetailScreen: View {
    let item: Item
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    /// This item, while its deletion waits for a yes (#260).
    @State private var deleting: Item?
    /// Whether "Edit name" is showing (#281).
    @State private var isRenaming = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var editing: EditedEntry?
    /// The entry just deleted, while it can still be put back.
    @State private var undo: DeletedEntry?
    /// Bumped on every delete, for the tear haptic.
    @State private var deletions = 0
    /// The photos open full size, from which (#298).
    @State private var viewing: PhotoViewerRequest?
    @Namespace private var photoNamespace

    /// How long "Undo" stays up (longer with VoiceOver, to reach it).
    private var undoWindow: Duration {
        voiceOver ? .seconds(12) : .seconds(6)
    }

    private var collection: ExperienceCollection? {
        item.collection
    }

    private var repository: Repository {
        Repository(context: context)
    }

    private var rank: Int? {
        guard let collection else { return nil }
        return repository.ranking(of: collection).firstIndex { $0.id == item.id }
    }

    private var photos: [Photo] {
        item.entriesNewestFirst.flatMap { repository.photos(of: $0) }
    }

    /// Opens the thing's photos full size, at `photo`.
    private func view(_ photos: [Photo], from photo: Photo) {
        viewing = PhotoViewerRequest(photos: photos.map(ViewablePhoto.init), start: photo.id.uuidString)
    }

    private func viewCover() {
        guard let cover = repository.coverPhoto(of: item) else { return }
        view(photos, from: cover)
    }

    var body: some View {
        // Deleted: nothing to show while the page goes back.
        if item.isDeleted || item.modelContext == nil {
            Color.clear
        } else {
            page
                .claimsDrawer(collection)
                .toolbar { menu }
        }
    }

    private var menu: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button("Edit name", systemImage: "pencil") {
                    isRenaming = true
                }
                .accessibilityIdentifier("editItemName")
                Button("Delete \(item.name)", systemImage: "trash", role: .destructive) {
                    deleting = item
                }
                .accessibilityIdentifier("deleteItem")
            } label: {
                Image(systemName: "ellipsis")
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("itemMenu")
            // On the button, so the question comes out of the menu that asked it.
            .confirmsItemDeletion($deleting, deleted: goBack)
            .renamesItem(item, isRenaming: $isRenaming, merged: { dismiss() })
        }
    }

    /// The item is about to go: tear, and back to the drawer.
    private func goBack() {
        deletions += 1
        dismiss()
    }

    private var page: some View {
        // Each is a fetch: worked out once a render, not again for every row that wants it.
        let photos = photos
        let rank = rank
        let cover = repository.coverPhoto(of: item)
        let entries = item.entriesNewestFirst
        return List {
            Group {
                if let collection {
                    ItemKeepsake(item: item, collection: collection, rank: rank.map { $0 + 1 })
                        .frame(maxWidth: .infinity)
                        .overlay(alignment: .bottomTrailing) {
                            // Hanging below the keepsake, so it doesn't hide what's on it.
                            CoverPolaroid(item: item, side: 84)
                                .photoViewerSource(id: cover?.id.uuidString ?? "", in: photoNamespace)
                                .contentShape(Rectangle())
                                .onTapGesture { viewCover() }
                                .accessibilityAction(named: "Open the cover full size") { viewCover() }
                                .offset(x: -Spacing.small, y: 56)
                        }
                    header(collection, rank: rank)
                    // Where it is, and the way to it on the Atlas.
                    ItemPlaceCard(item: item)
                    // A picture from Wikimedia Commons when it has no photo of its own (#282).
                    ThingPictureRow(item: item, hasOwnPhotos: !photos.isEmpty)
                }
                if !photos.isEmpty {
                    PhotoStrip(
                        photos: photos,
                        coverID: cover?.id,
                        chosen: item.chosenCoverID != nil,
                        namespace: photoNamespace,
                        open: { view(photos, from: $0) },
                        setCover: { try? repository.setCover($0, for: item) },
                    )
                }
            }
            .listRowInsets(EdgeInsets(top: Spacing.small, leading: Spacing.large, bottom: Spacing.small, trailing: Spacing.large))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            // The visits, newest first, as one thread of dots.
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                entryRow(entry, isFirst: index == 0, isLast: index == entries.count - 1)
                    .listRowInsets(EdgeInsets(top: 0, leading: Spacing.large, bottom: 0, trailing: Spacing.large))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Palette.background.color)
        .photoViewer($viewing, zoomingFrom: photoNamespace)
        .navigationTitle(item.name)
        .navigationBarTitleDisplayModeInline()
        .accessibilityIdentifier("itemDetail")
        .overlay(alignment: .top) {
            if let undo {
                UndoToast(deleted: undo) { putBack(undo) }
                    .padding(.top, Spacing.small)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .task(id: undo?.id) {
            guard undo != nil else { return }
            try? await Task.sleep(for: undoWindow)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.animation(Motion.settle, reduceMotion: reduceMotion)) { undo = nil }
        }
        .haptic(.tear, trigger: deletions)
        .sheet(item: $editing) { entry in
            EntryDetailsSheet(entryID: entry.id, onDelete: offerUndo)
        }
    }

    private func entryRow(_ entry: Entry, isFirst: Bool, isLast: Bool) -> some View {
        Button {
            editing = EditedEntry(id: entry.id)
        } label: {
            EntryRow(entry: entry, isFirst: isFirst, isLast: isLast)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("itemEntry")
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                delete(entry)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .accessibilityIdentifier("deleteEntry")
        }
    }

    private func delete(_ entry: Entry) {
        guard let deleted = try? repository.deleteEntry(entry) else { return }
        offerUndo(deleted)
    }

    private func offerUndo(_ deleted: DeletedEntry) {
        deletions += 1
        withAnimation(Motion.animation(Motion.settle, reduceMotion: reduceMotion)) { undo = deleted }
        AccessibilityNotification.Announcement(UndoToast.words(for: deleted)).post()
    }

    private func putBack(_ deleted: DeletedEntry) {
        _ = try? repository.restore(deleted)
        withAnimation(Motion.animation(Motion.settle, reduceMotion: reduceMotion)) { undo = nil }
    }

    /// Where it ranks or how it landed, how often, and where: under the keepsake, with room for
    /// the polaroid hanging off its corner.
    private func header(_ collection: ExperienceCollection, rank: Int?) -> some View {
        let stats = ItemStats(item: item, collection: collection, rank: rank)
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                if let rankLine = stats.rankLine {
                    Text(rankLine)
                        .font(.system(.title3, design: .serif, weight: .semibold))
                        .foregroundStyle(Palette.brand.color)
                        .accessibilityIdentifier("itemRank")
                }
                if let relish = stats.relish {
                    Text(relish)
                        .font(.system(.title3, design: .serif, weight: .semibold).italic())
                        .foregroundStyle(Palette.brand.color)
                        .accessibilityIdentifier("itemRelish")
                }
            }
            MacronBar(progress: 1)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(stats.countLine)
                .typeToken(.callout)
                .foregroundStyle(Palette.textSecondary.color)
                .accessibilityIdentifier("itemCount")
            // With a position, the address is under the map instead.
            if let place = item.placeAddress, item.latitude == nil || collection.kind == .countries {
                Label(place, systemImage: "mappin")
                    .typeToken(.caption)
                    .foregroundStyle(Palette.textSecondary.color)
            }
        }
        .padding(.top, Spacing.small)
        // Clear of the polaroid hanging off the keepsake's corner.
        .padding(.trailing, 96)
    }
}

/// "Deleted your 12 Nov visit · Undo", over the top of the page for a few seconds.
private struct UndoToast: View {
    let deleted: DeletedEntry
    let onUndo: () -> Void

    static func words(for deleted: DeletedEntry) -> String {
        "Deleted \(deleted.date.formatted(date: .abbreviated, time: .omitted))"
    }

    var body: some View {
        HStack(spacing: Spacing.medium) {
            Text(Self.words(for: deleted))
                .typeToken(.callout)
                .foregroundStyle(Palette.textPrimary.color)
                .accessibilityIdentifier("undoToast")
            Button("Undo", action: onUndo)
                .font(.callout.weight(.semibold))
                .foregroundStyle(Palette.brand.color)
                .accessibilityIdentifier("undoDelete")
        }
        .padding(.horizontal, Spacing.large)
        .padding(.vertical, Spacing.small)
        .glassEffect(.regular, in: Capsule())
    }
}

/// The entry whose details are open.
private struct EditedEntry: Identifiable {
    let id: UUID
}

/// One encounter on the thread of visits: a dot, when, how it landed, who with, and the start of
/// the note. The thread runs on to the next visit.
private struct EntryRow: View {
    let entry: Entry
    let isFirst: Bool
    let isLast: Bool

    private var subtitle: String {
        var parts: [String] = []
        if let rating = entry.rating, let word = Relish.word(for: rating) {
            parts.append("\(word) \(RelishInput.numeral(rating))")
        }
        let people = (entry.people ?? []).map(\.name).sorted()
        if !people.isEmpty {
            parts.append("with \(people.formatted(.list(type: .and)))")
        }
        if let photos = entry.photos, !photos.isEmpty {
            parts.append(VideoText.count(photos: photos.count { !$0.isVideo }, videos: photos.count(where: \.isVideo)))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.medium) {
            thread
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.system(.headline, design: .serif))
                    .foregroundStyle(Palette.textPrimary.color)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .typeToken(.caption)
                        .foregroundStyle(Palette.textSecondary.color)
                }
                if !entry.notes.isEmpty {
                    Text(entry.notes)
                        .font(.system(.callout, design: .serif).italic())
                        .foregroundStyle(Palette.textPrimary.color)
                        .lineLimit(2)
                }
            }
            .padding(.vertical, Spacing.small)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.textSecondary.color.opacity(0.6))
                .padding(.top, Spacing.small + 2)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// The dot for this visit, on a line joining it to the ones before and after.
    private var thread: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(isFirst ? Color.clear : Palette.separator.color)
                .frame(width: 1.5, height: Spacing.small + 4)
            Circle()
                .fill(isFirst ? Palette.brand.color : Palette.surface.color)
                .overlay(Circle().strokeBorder(Palette.brand.color, lineWidth: 1.5))
                .frame(width: 11, height: 11)
            Rectangle()
                .fill(isLast ? Color.clear : Palette.separator.color)
                .frame(width: 1.5)
                .frame(maxHeight: .infinity)
        }
        .frame(width: 12)
        .accessibilityHidden(true)
    }
}

/// Every photo of the thing, newest entry first. Tap one to see it full size (#298); press and
/// hold to make it the cover.
private struct PhotoStrip: View {
    let photos: [Photo]
    /// The photo that's the cover now, and whether it was chosen (else it's just the newest).
    let coverID: UUID?
    let chosen: Bool
    let namespace: Namespace.ID
    let open: (Photo) -> Void
    /// Chooses a photo as the cover; nil goes back to the newest.
    let setCover: (Photo?) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.small) {
                ForEach(photos) { photo in
                    if let data = photo.thumbnailData {
                        PhotoThumbnail(id: photo.id.uuidString, data: data).image
                            .resizable()
                            .scaledToFill()
                            .frame(width: 96, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                            .photoViewerSource(id: photo.id.uuidString, in: namespace)
                            .contentShape(Rectangle())
                            .onTapGesture { open(photo) }
                            .accessibilityLabel(Self.label(for: photo) + (photo.id == coverID ? ", the cover" : ""))
                            .accessibilityAddTraits(.isButton)
                            .accessibilityHint("Opens it full size")
                            .accessibilityAction { open(photo) }
                            .overlay(alignment: .bottomLeading) {
                                if let duration = photo.videoDuration {
                                    VideoBadge(duration: duration)
                                }
                            }
                            .overlay(alignment: .topLeading) {
                                if photo.id == coverID {
                                    Image(systemName: "pin.fill")
                                        .font(.caption)
                                        .foregroundStyle(Palette.saffron.color)
                                        .padding(Spacing.xs)
                                        .accessibilityHidden(true)
                                }
                            }
                            .contextMenu {
                                Button("Use as the cover", systemImage: "pin") { setCover(photo) }
                                    .disabled(photo.id == coverID && chosen)
                                if chosen {
                                    Button("Back to the newest photo", systemImage: "arrow.uturn.backward") { setCover(nil) }
                                }
                            }
                            .accessibilityAction(named: "Use as the cover") { setCover(photo) }
                    }
                }
            }
        }
        .accessibilityIdentifier("itemPhotos")
    }

    private static func label(for photo: Photo) -> String {
        if photo.isVideo {
            return VideoText.label(duration: photo.videoDuration, takenAt: photo.takenAt)
        }
        guard let takenAt = photo.takenAt else { return "Photo" }
        return "Photo, \(takenAt.formatted(date: .abbreviated, time: .omitted))"
    }
}
