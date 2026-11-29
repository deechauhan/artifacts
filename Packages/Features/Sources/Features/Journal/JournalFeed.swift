import DesignSystem
import Model
import SwiftUI

/// The Journal once there are entries (#323, calmer): the newest month in full under its
/// italic masthead, and each earlier month folded into a chip that says what it held and opens it.
/// Months and cards are built lazily, so a feed of thousands scrolls as smoothly as a short one.
struct JournalFeed: View {
    let months: [JournalMonth]
    /// Earlier months opened from their chips.
    @State private var opened: Set<String> = []

    var body: some View {
        LazyVStack(alignment: .leading, spacing: Spacing.xl, pinnedViews: []) {
            ForEach(Array(months.enumerated()), id: \.element.id) { index, month in
                if index == 0 || opened.contains(month.id) {
                    Section {
                        entries(of: month)
                        if index > 0 {
                            Button("Fold \(MonthMasthead.title(of: month))", systemImage: "chevron.up") {
                                withAnimation(Motion.morph) { _ = opened.remove(month.id) }
                            }
                            .typeToken(.callout)
                            .tint(Palette.brand.color)
                            .accessibilityIdentifier("journalFoldMonth")
                        }
                    } header: {
                        MonthMasthead(month: month)
                    }
                } else {
                    MonthChip(month: month) {
                        withAnimation(Motion.morph) { _ = opened.insert(month.id) }
                    }
                }
            }
        }
    }

    private func entries(of month: JournalMonth) -> some View {
        ForEach(Array(month.entries.enumerated()), id: \.element.id) { index, entry in
            if let item = entry.item, let collection = item.collection {
                NavigationLink {
                    ItemDetailScreen(item: item)
                } label: {
                    EntryCard(entry: entry, item: item, collection: collection)
                }
                .buttonStyle(.plain)
                .paperTilt(index.isMultiple(of: 2) ? -1 : 1)
                .accessibilityIdentifier("journalEntry")
            }
        }
    }
}

/// An earlier month, folded (#323): its name in the serif, how many keepsakes and what they were,
/// on one quiet line. Tap to open it.
struct MonthChip: View {
    let month: JournalMonth
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Text(MonthMasthead.title(of: month))
                    .font(.system(.title3, design: .serif).italic())
                    .foregroundStyle(Palette.textPrimary.color)
                Text(month.summary)
                    .typeToken(.caption)
                    .foregroundStyle(Palette.textSecondary.color)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(month.entries.count.formatted())
                    .font(.system(.callout, design: .serif, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Palette.brand.color)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary.color)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, Spacing.medium)
            .background(Palette.surface.color, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(MonthMasthead.title(of: month)), \(JournalText.keepsakes(month.entries.count)): \(month.summary)")
        .accessibilityHint("Opens the month")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("journalMonthChip")
    }
}

/// The Journal's words.
enum JournalText {
    /// "1 keepsake", "12 keepsakes".
    static func keepsakes(_ count: Int) -> String {
        count == 1 ? "1 keepsake" : "\(count) keepsakes"
    }
}

/// "November", with the year once it isn't this year's, and what the month held under a macron.
struct MonthMasthead: View {
    let month: JournalMonth

    /// "November", with the year once it isn't this year's.
    static func title(of month: JournalMonth) -> String {
        let sameYear = Calendar.current.isDate(month.start, equalTo: .now, toGranularity: .year)
        return month.start.formatted(sameYear ? .dateTime.month(.wide) : .dateTime.month(.wide).year())
    }

    private var title: String {
        Self.title(of: month)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .typeToken(.masthead)
                .foregroundStyle(Palette.textPrimary.color)
                .accessibilityAddTraits(.isHeader)
            Text(month.summary)
                .typeToken(.callout)
                .foregroundStyle(Palette.textSecondary.color)
            MacronBar(progress: 0.12, height: 3)
                .frame(width: 56)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("journalMonth")
    }
}

/// One sealed keepsake in the feed: the item drawn as its collection's keepsake, how it landed,
/// and the photos taken with it.
struct EntryCard: View {
    let entry: Entry
    let item: Item
    let collection: ExperienceCollection

    private var landed: String? {
        guard let rating = entry.rating, let word = Relish.word(for: rating) else { return nil }
        return "\(word) \(RelishInput.numeral(rating))"
    }

    private var thumbnails: [PhotoThumbnail] {
        let all = (entry.photos ?? []).compactMap { photo in
            photo.thumbnailData.map { PhotoThumbnail(id: photo.id.uuidString, data: $0) }
        }
        return Array(all.prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            ItemKeepsake(item: item, collection: collection, entry: entry)
                .frame(maxWidth: .infinity)
            if let landed {
                Text(landed)
                    .font(.system(.callout, design: .serif).italic())
                    .foregroundStyle(Palette.textSecondary.color)
                    .padding(.horizontal, Spacing.small)
            }
            if !thumbnails.isEmpty {
                HStack(spacing: Spacing.small) {
                    ForEach(thumbnails) { thumbnail in
                        thumbnail.image
                            .resizable()
                            .scaledToFill()
                            .frame(width: 64, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, Spacing.small)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(item.name)")
    }
}
