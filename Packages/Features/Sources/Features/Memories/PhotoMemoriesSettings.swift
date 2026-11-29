import DesignSystem
import SwiftUI

/// Settings → Photo memories (#290): how the whole-library scan is going, and its options. The
/// way in is the Journal; this is only for options. Pause or resume it, start it over, say where
/// you live, and the older, more manual views.
struct PhotoMemoriesSettings: View {
    @State private var scanner = MemoryScanner.shared
    @State private var isConfirmingReset = false
    @AppStorage(CloudPhotos.downloadsKey) private var downloadsFromICloud = true

    var body: some View {
        List {
            Section {
                Text(
                    """
                    Artifacts looks through all your photos, on this phone, for trips, cafés, \
                    restaurants, flights and films, and offers them to keep in the Journal. It starts \
                    there, and carries on in the background while your phone is charging.
                    """,
                )
                .typeToken(.callout)
                .foregroundStyle(Palette.textSecondary.color)
            }
            Section("Progress") {
                statusRow
                if scanner.phase == .scanning || scanner.phase == .reading {
                    Button("Pause", systemImage: "pause.circle") { scanner.pause() }
                        .accessibilityIdentifier("settingsScanPause")
                } else if scanner.phase == .paused {
                    Button("Resume", systemImage: "play.circle") { Task { await scanner.run() } }
                        .accessibilityIdentifier("settingsScanResume")
                }
                LabeledContent("Memories waiting", value: "\(scanner.pending.count)")
                LabeledContent("Read from iCloud", value: "\(scanner.state.fromICloud ?? 0)")
                    .accessibilityIdentifier("scanFromICloud")
                if let unreadable = scanner.state.unreadable, !unreadable.isEmpty {
                    LabeledContent("Not read yet", value: "\(unreadable.count)")
                }
                Button("Start over", systemImage: "arrow.counterclockwise", role: .destructive) {
                    isConfirmingReset = true
                }
                .accessibilityIdentifier("settingsScanReset")
            }
            Section {
                Toggle("Download from iCloud", isOn: $downloadsFromICloud)
                    .accessibilityIdentifier("iCloudDownloadsToggle")
            } header: {
                Text("Photos kept in iCloud")
            } footer: {
                Text(
                    """
                    Photos and videos Photos keeps in iCloud to save space (the ones that look blurred \
                    until opened) are looked at too. With this on, a medium-size copy is downloaded from \
                    your iCloud, on Wi-Fi only; with it off, the small preview on your phone is used. \
                    Either way, nothing goes anywhere else.
                    """,
                )
            }
            Section {
                NavigationLink {
                    WhereYouLiveView()
                } label: {
                    Label("Where you live", systemImage: "house")
                }
                .accessibilityIdentifier("whereYouLiveLink")
            }
            Section("Advanced") {
                NavigationLink {
                    PhotoBackfillView()
                } label: {
                    Label("Find places in my photos", systemImage: "photo.on.rectangle.angled")
                }
                .accessibilityIdentifier("photoPlacesLink")
                NavigationLink {
                    PhotoInsightView()
                } label: {
                    Label("Labs: how it decides", systemImage: "sparkle.magnifyingglass")
                }
                .accessibilityIdentifier("photoInsightLink")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background.color)
        .navigationTitle("Photo memories")
        .confirmationDialog("Start over?", isPresented: $isConfirmingReset, titleVisibility: .visible) {
            Button("Start over", role: .destructive) { scanner.startOver() }
                .accessibilityIdentifier("confirmScanReset")
        } message: {
            Text(
                """
                It forgets what it has looked at and goes through your photos again from the newest. \
                What you've already kept stays.
                """,
            )
        }
    }

    private var finishedLine: String {
        guard let finished = scanner.state.finishedAt else { return "All looked through." }
        return "All looked through, \(finished.formatted(date: .abbreviated, time: .omitted))."
    }

    private var statusRow: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            switch scanner.phase {
            case .idle:
                Text("Not started. Open the Journal to begin.")
            case .denied:
                Text("Artifacts can't read your photos. You can allow it in Settings.")
            case .reading:
                Text("Counting your photos…")
            case .scanning, .paused:
                ProgressView(value: scanner.state.progress)
                    .tint(Palette.brand.color)
                Text("\(scanner.state.processed.count.formatted()) of \(scanner.state.total.formatted()) moments")
                    .typeToken(.caption)
                    .foregroundStyle(Palette.textSecondary.color)
            case .finished:
                Text(finishedLine)
            }
        }
        .typeToken(.body)
        .accessibilityIdentifier("settingsScanStatus")
    }
}
