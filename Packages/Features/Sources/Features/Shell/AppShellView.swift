import DesignSystem
import Inbox
import Model
import Storage
import SwiftData
import SwiftUI

/// The Keepsakes shell: Journal, Collections and Atlas, plus an always-available glass
/// "Savour something" pill. Tap it for quick-log; hold it and a hand of blank keepsakes fans out
/// over the screen to draw from.
public struct AppShellView: View {
    /// How long the savoured toast stays. UI tests run on slow simulators that can take seconds
    /// to look for it, so they get far longer (#215).
    private static let toastSeconds = ProcessInfo.processInfo.arguments.contains("-inMemoryStore") ? 30 : 4

    /// Persisted so the app reopens on the tab you left it on.
    @AppStorage(AppTab.storageKey) private var selectedTabRaw = AppTab.journal.rawValue
    @Query(
        filter: #Predicate<ExperienceCollection> { !$0.isHidden },
        sort: [SortDescriptor(\ExperienceCollection.sortIndex), SortDescriptor(\ExperienceCollection.name)],
    )
    private var collections: [ExperienceCollection]
    /// Quick-log while it's open, carrying the blank it opened on. An item, not a flag: a sheet
    /// shown from a flag is built from the shell's last render, so a blank drawn in the same tap
    /// (a Journal start chip) arrived as nil and the grid asked again (#186).
    @State private var quickLog: OpenQuickLog?
    /// Between asking the sheet to close and it having gone: a sheet asked to open in that
    /// window is dropped, so the request waits for `onDismiss`.
    @State private var isClosingQuickLog = false
    @State private var pendingOpen: PendingQuickLog?
    /// The toast waiting for the sheet to finish closing.
    @State private var pendingToast: String?
    /// The entry just sealed: tapping the toast opens its details.
    @State private var sealedEntry: UUID?
    @State private var editingEntry: EditingEntry?
    @State private var hand = HandState()
    @State private var pillFrame = PillFrame()
    @State private var currentDrawer = CurrentDrawer()
    /// "Show on the Atlas" from a thing's page: switches to the Atlas, which shows it.
    @State private var atlasRequest = AtlasRequest()
    /// Bumped when photos shared to Artifacts were offered as memories: the Journal opens them.
    @State private var sharedMemories = 0
    @State private var isTakingShared = false
    @Environment(\.scenePhase) private var scenePhase
    /// "Savoured in 6.4 s · it's in your Cafés drawer", for a few seconds after sealing.
    @State private var toast: String?

    public init() {}

    public var body: some View {
        TabView(selection: selection) {
            ForEach(AppTab.allCases) { tab in
                Tab(tab.title, systemImage: tab.symbol, value: tab) {
                    screen(for: tab)
                }
            }
        }
        .quickLogAccessory(pill)
        .overlay { handOverlay }
        .overlay {
            PillPressCatcher(
                collections: collections,
                frame: pillFrame,
                hand: $hand,
                onTap: { openQuickLog(drawing: drawerInFront) },
                onDraw: { openQuickLog(drawing: $0) },
            )
        }
        .sheet(item: $quickLog, onDismiss: quickLogClosed) { open in
            QuickLogSheet(drawn: open.drawn, shared: open.shared) { words, entry in
                // The shell closes the sheet; the toast shows once it has really gone.
                pendingToast = words
                sealedEntry = entry
                isClosingQuickLog = true
                quickLog = nil
            }
        }
        .overlay(alignment: .top) {
            if let toast {
                SavouredToast(text: toast) {
                    guard let sealedEntry else { return }
                    withAnimation(Motion.settle) { self.toast = nil }
                    editingEntry = EditingEntry(id: sealedEntry)
                }
                .padding(.top, Spacing.small)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .task(id: toast) {
            guard toast != nil else { return }
            try? await Task.sleep(for: .seconds(Self.toastSeconds))
            withAnimation(Motion.settle) { toast = nil }
        }
        .sheet(item: $editingEntry) { entry in
            EntryDetailsSheet(entryID: entry.id)
        }
        .environment(currentDrawer)
        .environment(atlasRequest)
        .onChange(of: atlasRequest.pending) { _, place in
            if place != nil {
                selectedTabRaw = AppTab.atlas.rawValue
            }
        }
        // Outermost, so the sheets presented from here (quick-log, an entry's details) are plum
        // too, not system blue.
        .tint(Palette.brand.color)
        // What was shared to Artifacts while it was away (#300).
        .task { await takeShared() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await takeShared() }
            }
        }
        .task {
            // The globe's outlines take a moment to build: build them off the main thread now,
            // so opening the Atlas or the Countries drawer doesn't stall on them later.
            await Task.detached(priority: .utility) { _ = InkGlobeWorld.shared }.value
        }
    }

    /// The drawer you're in on the Collections tab: a tap on the pill draws its blank (#259).
    private var drawerInFront: ExperienceCollection? {
        guard selection.wrappedValue == .collections, let id = currentDrawer.collectionID else { return nil }
        return collections.first { $0.id == id }
    }

    /// The savour pill — shown above the tab bar on every tab.
    private var pill: some View {
        SavourPill(
            collections: collections,
            frame: pillFrame,
            tapDraws: drawerInFront,
            onTap: { openQuickLog(drawing: drawerInFront) },
            onDraw: { openQuickLog(drawing: $0) },
        )
    }

    /// The hand fans out over everything, centred on the pill.
    @ViewBuilder
    private var handOverlay: some View {
        if hand.isShown {
            GeometryReader { proxy in
                let frame = proxy.frame(in: .global)
                HandOfBlanks(collections: Array(collections.prefix(HandLayout.maximumCount)), selection: hand.selection)
                    .position(x: pillFrame.centre.x - frame.minX, y: pillFrame.centre.y - frame.minY)
            }
            .ignoresSafeArea()
            .background(Palette.background.color.opacity(0.35).ignoresSafeArea())
            // The press that brought the hand out keeps tracking on the catcher over the pill.
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    private func openQuickLog(drawing collection: ExperienceCollection?, shared: SharedDraft? = nil) {
        guard !isClosingQuickLog else {
            pendingOpen = PendingQuickLog(drawing: collection, shared: shared)
            return
        }
        // A new blank replaces the last keepsake's toast, so the next one shows afresh.
        toast = nil
        quickLog = OpenQuickLog(drawn: collection, shared: shared)
    }

    /// Takes photos shared to Artifacts (#300): moments it recognises wait first in the Journal's
    /// memories, which open; the rest open quick-log with their photos.
    private func takeShared() async {
        guard !isTakingShared, let inbox = SharedInbox.shared, !inbox.items().isEmpty else { return }
        isTakingShared = true
        defer { isTakingShared = false }
        let outcome = await SharedPhotoIntake.take(from: inbox, scanner: .shared)
        if outcome.offered > 0 {
            selectedTabRaw = AppTab.journal.rawValue
            sharedMemories += 1
        } else if let draft = outcome.draft {
            openQuickLog(drawing: nil, shared: draft)
        }
    }

    /// The sheet has finished closing (sealed, cancelled or swiped away): show the toast, and
    /// open quick-log again if the pill was tapped while it was on its way out.
    private func quickLogClosed() {
        isClosingQuickLog = false
        if let words = pendingToast {
            pendingToast = nil
            withAnimation(Motion.settle) { toast = words }
        }
        if let pending = pendingOpen {
            pendingOpen = nil
            openQuickLog(drawing: pending.drawing, shared: pending.shared)
        }
    }

    private var selection: Binding<AppTab> {
        Binding(
            get: { AppTab.restored(from: selectedTabRaw) },
            set: { selectedTabRaw = $0.rawValue },
        )
    }

    @ViewBuilder
    private func screen(for tab: AppTab) -> some View {
        switch tab {
        case .journal:
            // A start chip draws its own blank; if that collection is hidden, the grid asks.
            JournalScreen(
                sharedMemories: sharedMemories,
                onSavour: { kind in openQuickLog(drawing: collections.first { $0.kind == kind }) },
            )
        case .collections:
            CollectionsScreen()
        case .atlas:
            AtlasScreen()
        }
    }
}

#Preview {
    AppShellView()
        .modelContainer(PreviewData.container)
}

#if os(iOS)
    private extension View {
        /// iOS 26 tab-bar accessory: shown above the tab bar on every tab.
        func quickLogAccessory(_ pill: some View) -> some View {
            tabViewBottomAccessory { pill }
        }
    }

#else
    private extension View {
        /// macOS (package tests only): a bottom inset instead of the iOS tab-bar accessory.
        func quickLogAccessory(_ pill: some View) -> some View {
            safeAreaInset(edge: .bottom) { pill.padding() }
        }
    }
#endif

/// The entry whose details are open.
private struct EditingEntry: Identifiable {
    let id: UUID
}

/// Quick-log as it was opened: on a drawn blank, or on the grid.
private struct OpenQuickLog: Identifiable {
    let id = UUID()
    let drawn: ExperienceCollection?
    var shared: SharedDraft?
}

/// A quick-log asked for while the last one was still closing.
private struct PendingQuickLog {
    let drawing: ExperienceCollection?
    var shared: SharedDraft?
}

/// The toast after sealing a keepsake: how long it took and which drawer it's in.
private struct SavouredToast: View {
    let text: String
    /// Opens the new entry's details.
    let addDetails: () -> Void
    @ScaledMetric(relativeTo: .callout) private var badge: CGFloat = 22

    var body: some View {
        Button(action: addDetails) {
            content
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityHint("Add when, who with and tags")
        .accessibilityIdentifier("savouredToast")
    }

    private var content: some View {
        HStack(spacing: Spacing.small) {
            Text("ā")
                .font(.system(.footnote, design: .serif, weight: .heavy))
                .foregroundStyle(Palette.onBrand.color)
                .frame(width: badge, height: badge)
                .background(Palette.brand.color, in: Circle())
            Text(text)
                .typeToken(.callout)
                .foregroundStyle(Palette.textPrimary.color)
            Image(systemName: "square.and.pencil")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.brand.color)
        }
        .padding(.horizontal, Spacing.medium)
        .padding(.vertical, Spacing.small)
        .glassEffect(.regular, in: Capsule())
    }
}
