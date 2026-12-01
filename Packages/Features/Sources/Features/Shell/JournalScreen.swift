import DesignSystem
import Model
import Storage
import SwiftData
import SwiftUI

/// Home. Until entries exist (quick-log, E6) it shows the empty Journal from the concept:
/// a breathing ghost keepsake and three ways to start. Settings sits behind the ā avatar.
struct JournalScreen: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShowingSettings = false
    /// Memories from your photos (#279, #297): the icon, its sheet and the feed card share it.
    @State private var memories = MemoriesModel()
    @State private var isShowingMemories = false
    @AppStorage(MemoriesModel.introducedKey) private var memoriesIntroduced = false
    @AppStorage(OnboardingStore.completedKey) private var hasOnboarded = false
    @Environment(\.modelContext) private var context
    @State private var breathe = false
    /// What's typed in the search field; empty shows the Journal.
    @State private var query = ""
    @AppStorage(OnThisDayReminder.enabledKey) private var remindersOn = false
    /// Every entry, newest first; the feed groups them by month.
    @Query(sort: \Entry.date, order: .reverse) private var entries: [Entry]
    /// How many slow breaths the ghost keepsake takes when the Journal appears.
    static let breaths = 3
    /// Bumped when photos shared to Artifacts were offered as memories (#300): they open.
    var sharedMemories = 0
    @State private var openedShared = 0
    /// Opens quick-log with that kind's blank already drawn.
    let onSavour: (CollectionKind) -> Void

    private var month: String {
        Date.now.formatted(.dateTime.month(.wide))
    }

    var body: some View {
        NavigationStack {
            Group {
                if GlobalSearch.trimmed(query).isEmpty {
                    feed
                } else {
                    SearchResultsList(query: query)
                }
            }
            .background(Palette.background.color)
            .navigationTitle("Journal")
            // Always showing (not tucked under the title until you pull down): it's where you ask
            // your Artifacts things too (#317).
            .searchable(text: $query, placement: .navigationBarDrawerCompat, prompt: "Search or ask")
            .toolbar {
                if Self.showsMemories {
                    ToolbarItem(placement: .automatic) {
                        MemoriesButton(model: memories) { isShowingMemories = true }
                    }
                }
                ToolbarItem(placement: .automatic) {
                    NavigationLink {
                        TripsScreen()
                    } label: {
                        Image(systemName: "suitcase.rolling")
                    }
                    .accessibilityLabel("Trips")
                    .accessibilityIdentifier("tripsButton")
                }
                ToolbarItem(placement: .topBarLeadingCompat) {
                    Button {
                        isShowingSettings = true
                    } label: {
                        Text("ā")
                            .font(.system(size: 17, weight: .heavy, design: .serif))
                            .foregroundStyle(Palette.brand.color)
                    }
                    .accessibilityLabel("Settings")
                    .accessibilityIdentifier("settingsButton")
                }
            }
            .sheet(isPresented: $isShowingSettings) {
                SettingsScreen()
                    // Where you live may have changed there.
                    .onDisappear { memories.reloadHome(repository: Repository(context: context)) }
            }
            .sheet(isPresented: $isShowingMemories) {
                PhotoMemoriesSheet(model: memories)
            }
        }
        .task(id: hasOnboarded || Self.skipsOnboarding) { introduceMemories() }
        // Photos shared to Artifacts: their memories open, first in the queue (#300).
        .task(id: sharedMemories) {
            guard sharedMemories > openedShared else { return }
            openedShared = sharedMemories
            isShowingMemories = true
        }
        // Carries on looking where it left off, once it knows where you live.
        .task(id: memories.needsHome) {
            guard Self.showsMemories, !memories.needsHome else { return }
            await memories.resumeIfNeeded(repository: Repository(context: context))
        }
    }

    private static let showsMemories = !ProcessInfo.processInfo.arguments.contains("-skipMemories")
    private static let skipsOnboarding = ProcessInfo.processInfo.arguments.contains("-skipOnboarding")

    /// The first time, once onboarding's done, the photo-memories sheet opens by itself if it has
    /// something to ask (where you live, or whether to look); after that it's the icon.
    private func introduceMemories() {
        guard Self.showsMemories, hasOnboarded || Self.skipsOnboarding, !memoriesIntroduced else { return }
        memoriesIntroduced = true
        if memories.needsHome || memories.phase == .invite {
            isShowingMemories = true
        }
    }

    /// The Journal itself: the feed once there are entries, the empty Journal before.
    private var feed: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                // Memories from your photos, only while some are waiting (#279, #297). UI tests
                // leave it out unless they're about it (`-memories`).
                if Self.showsMemories {
                    MemoriesCard(model: memories)
                }
                let months = JournalMonths.group(entries)
                if months.isEmpty {
                    emptyJournal
                } else {
                    VStack(alignment: .leading, spacing: Spacing.xl) {
                        let anniversaries = OnThisDay.anniversaries(in: entries, on: .now)
                        if !anniversaries.isEmpty {
                            OnThisDayCard(anniversaries: anniversaries)
                        }
                        JournalFeed(months: months)
                    }
                }
            }
            .padding(Spacing.large)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Tomorrow's "on this day" reminder, when they're on.
        .task(id: entries.count) {
            if remindersOn {
                await OnThisDayReminder.reschedule(entries: entries, enabled: true)
            }
        }
    }

    /// Before the first keepsake: the month, a ghost where it will land, and three ways to start.
    private var emptyJournal: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            Text(month)
                .typeToken(.masthead)
                .foregroundStyle(Palette.textPrimary.color)
                .accessibilityAddTraits(.isHeader)
            ghostKeepsake
            VStack(alignment: .leading, spacing: Spacing.medium) {
                Text("Start with something you loved:")
                    .typeToken(.voice)
                    .foregroundStyle(Palette.textSecondary.color)
                startChip("Stamp your countries", symbol: "globe.europe.africa.fill", accent: .country, kind: .countries)
                startChip("Your favourite café", symbol: "cup.and.saucer.fill", accent: .cafe, kind: .cafes)
                startChip("The last film you saw", symbol: "film.fill", accent: .film, kind: .films)
            }
        }
    }

    /// A dashed outline where the first keepsake will land. It breathes a few times when the
    /// Journal appears, then rests: ambient motion that never stops costs battery and attention,
    /// and keeps the app from ever going idle (which stalls UI tests).
    private var ghostKeepsake: some View {
        VStack(spacing: Spacing.small) {
            Text("your first keepsake")
                .typeToken(.voice)
                .foregroundStyle(Palette.textSecondary.color)
            Text("Seal something you savoured and it lands here.")
                .typeToken(.caption)
                .foregroundStyle(Palette.textSecondary.color)
        }
        .frame(maxWidth: .infinity, minHeight: 140)
        .background(
            RoundedRectangle(cornerRadius: Radius.keepsake)
                .strokeBorder(Palette.brand.color.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])),
        )
        .scaleEffect(breathe ? 1.02 : 1.0)
        .paperTilt(-1)
        .onAppear {
            guard !reduceMotion else { return }
            // Each breath is out and back; an odd count of halves ends smoothly on the out-breath
            // (an even count would snap there at the end).
            let halves = Self.breaths * 2 - 1
            withAnimation(.easeInOut(duration: 1.2).repeatCount(halves, autoreverses: true)) { breathe = true }
        }
        .onDisappear {
            // Reset without animating, so the next appearance breathes again from rest.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { breathe = false }
        }
        .accessibilityElement(children: .combine)
    }

    private func startChip(_ title: String, symbol: String, accent: CollectionAccent, kind: CollectionKind) -> some View {
        Button {
            onSavour(kind)
        } label: {
            HStack(spacing: Spacing.medium) {
                Image(systemName: symbol)
                    .foregroundStyle(accent.token.color)
                    .frame(width: 32, height: 32)
                    .background(accent.token.color.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.keepsake))
                    .accessibilityHidden(true)
                Text(title)
                    .typeToken(.body)
                    .foregroundStyle(Palette.textPrimary.color)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary.color)
                    .accessibilityHidden(true)
            }
            .padding(Spacing.medium)
            .background(Palette.surface.color, in: RoundedRectangle(cornerRadius: Radius.medium))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("start-\(kind.rawValue)")
    }
}

extension ToolbarItemPlacement {
    /// Leading toolbar slot on iOS; automatic on macOS (package tests only).
    static var topBarLeadingCompat: ToolbarItemPlacement {
        #if os(iOS)
            .topBarLeading
        #else
            .automatic
        #endif
    }
}

extension SearchFieldPlacement {
    /// The search field always showing under the title on iOS; automatic on macOS (package tests).
    static var navigationBarDrawerCompat: SearchFieldPlacement {
        #if os(iOS)
            .navigationBarDrawer(displayMode: .always)
        #else
            .automatic
        #endif
    }
}
