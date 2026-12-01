import DesignSystem
import Model
import Storage
import SwiftData
import SwiftUI

/// Quick-log. Opened by a tap on the savour pill it lays the hand of blanks out as a grid, with
/// "Again?" chips for the latest things savoured (they skip straight to sealing); opened by
/// drawing from the hand it starts on the drawn blank. Then: what was it, the savour step for its
/// collection, and the seal. The print head (#154) will print guesses onto the blank.
struct QuickLogSheet: View {
    @ScaledMetric(relativeTo: .caption2) private var blankCell: CGFloat = 92
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(
        filter: #Predicate<ExperienceCollection> { !$0.isHidden },
        sort: [SortDescriptor(\ExperienceCollection.sortIndex), SortDescriptor(\ExperienceCollection.name)],
    )
    private var collections: [ExperienceCollection]
    @State private var drawn: ExperienceCollection?
    /// Something to savour again, from an "Again?" chip.
    @State private var again: Item?
    /// A sentence read into a draft, being checked (#316).
    @State private var written: WrittenDraft?
    /// When the sheet opened, for the "Savoured in 6.4 s" toast.
    @State private var startedAt = Date.now
    /// Called with the toast's words once a keepsake is sealed; the presenter closes the sheet.
    var onSealed: (String, UUID) -> Void = { _, _ in }

    /// Photos shared to Artifacts that it couldn't place (#300): the keepsake starts with them.
    let shared: SharedDraft?

    init(
        drawn: ExperienceCollection? = nil,
        shared: SharedDraft? = nil,
        onSealed: @escaping (String, UUID) -> Void = { _, _ in },
    ) {
        _drawn = State(initialValue: drawn)
        self.shared = shared
        self.onSealed = onSealed
    }

    /// The latest few things savoured, newest first, one per item.
    private var recentItems: [Item] {
        let entries = (try? Repository(context: context).recentEntries(limit: 20)) ?? []
        var seen = Set<UUID>()
        return Array(entries.compactMap(\.item).filter { seen.insert($0.id).inserted }.prefix(3))
    }

    var body: some View {
        NavigationStack {
            Group {
                if let drawn {
                    QuickLogFlowView(
                        collection: drawn,
                        again: again,
                        shared: shared,
                        startedAt: startedAt,
                        onSealed: onSealed,
                    )
                    .id(drawn.id)
                } else if let written {
                    WrittenDraftView(
                        draft: written,
                        collections: collections,
                        startedAt: startedAt,
                        onSealed: onSealed,
                        onCancel: { withAnimation { self.written = nil } },
                    )
                } else {
                    hand
                }
            }
            .background(Palette.background.color)
            .navigationTitle(drawn?.savourPhrase ?? (written == nil ? "What did you savour?" : "Is that it?"))
            .navigationBarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // The sheet's close glyph, as system sheets have it: toolbar text stops
                    // growing at accessibility sizes, a glyph doesn't need to.
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Cancel")
                }
                if drawn != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Draw another") {
                            withAnimation(Motion.animation(Motion.settle, reduceMotion: reduceMotion)) {
                                drawn = nil
                                again = nil
                            }
                        }
                        .accessibilityIdentifier("drawAnotherButton")
                    }
                }
            }
        }
        // The hand fits half a screen; once a blank is drawn the flow needs the whole sheet, so
        // the note and the seal are never below the fold.
        .presentationDetents(drawn == nil && written == nil ? [.medium, .large] : [.large])
    }

    /// The tap path: the same blanks as the hand, as a grid, plus "Again?" chips.
    /// Cells widen with the text size so the names under the blanks can grow.
    private var hand: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.large) {
                if let shared {
                    SharedPhotosBanner(draft: shared)
                }
                // Or write it in a sentence, where Apple's on-device model is (#316).
                if SentenceReader.isAvailable {
                    WriteItField(collections: collections) { draft in
                        withAnimation(Motion.animation(Motion.settle, reduceMotion: reduceMotion)) { written = draft }
                    }
                }
                if !recentItems.isEmpty {
                    AgainChips(items: recentItems) { item in
                        again = item
                        draw(item.collection)
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: blankCell), spacing: Spacing.medium)], spacing: Spacing.large) {
                    ForEach(collections) { collection in
                        Button {
                            draw(collection)
                        } label: {
                            VStack(spacing: Spacing.small) {
                                BlankKeepsake(collection: collection)
                                Text(collection.name)
                                    .typeToken(.caption)
                                    .foregroundStyle(Palette.textPrimary.color)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            // The whole cell's width, not just the blank's, so a long name has
                            // room to grow and wrap with Dynamic Type (#251).
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(collection.savourPhrase)
                        .accessibilityIdentifier("blank-\(collection.kind.rawValue)-\(collection.name)")
                    }
                }
            }
            .padding(Spacing.large)
        }
    }

    private func draw(_ collection: ExperienceCollection?) {
        guard let collection else { return }
        withAnimation(Motion.animation(Motion.settle, reduceMotion: reduceMotion)) {
            drawn = collection
        }
    }
}

/// "Again?" chips: the latest things savoured, one tap from logging them again.
private struct AgainChips: View {
    let items: [Item]
    let draw: (Item) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text("Again?")
                .font(.system(.subheadline, design: .serif).italic())
                .foregroundStyle(Palette.textSecondary.color)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.small) {
                    ForEach(items) { item in
                        Button(item.name) { draw(item) }
                            .buttonStyle(.bordered)
                            .tint(item.collection?.accent.token.color ?? Palette.brand.color)
                            .accessibilityLabel("Again: \(item.name)")
                    }
                }
            }
        }
    }
}

/// Over the blanks when photos were shared (#300): them, and the question.
struct SharedPhotosBanner: View {
    let draft: SharedDraft

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text(draft.photos.count == 1 ? "The photo you shared: what was it?" : "The photos you shared: what were they?")
                .font(.system(.title3, design: .serif).italic())
                .foregroundStyle(Palette.textPrimary.color)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.small) {
                    ForEach(Array(draft.photos.enumerated()), id: \.offset) { index, photo in
                        PhotoThumbnail(id: "shared-\(index)", data: photo.thumbnailData).image
                            .resizable()
                            .scaledToFill()
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                            .accessibilityHidden(true)
                    }
                }
            }
            Text("Pick what kind of thing it was. The keepsake keeps the photos.")
                .typeToken(.caption)
                .foregroundStyle(Palette.textSecondary.color)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sharedPhotos")
    }
}
