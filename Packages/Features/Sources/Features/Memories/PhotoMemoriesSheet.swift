import DesignSystem
import Geo
import Storage
import SwiftUI

/// Behind the Journal's photo-memories icon (#297): where you live, the invitation to look
/// through your photos, how far it has got (with Pause and Resume), and "all caught up". The
/// memories themselves are dealt in the Journal, where the card appears only while some are
/// waiting.
struct PhotoMemoriesSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let model: MemoriesModel

    private var repository: Repository {
        Repository(context: context)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.large) {
                    if model.needsHome {
                        HomeQuestionCard { model.setHome(countryCode: $0, repository: repository) }
                    } else {
                        switch model.phase {
                        case .invite: invite
                        case .denied: denied
                        case .allowed: allowed
                        }
                        options
                    }
                }
                .padding(Spacing.large)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Back from Where you live: trips follow the new home.
            .onAppear { model.reloadHome(repository: repository) }
            .background(Palette.background.color)
            .navigationTitle("Photo memories")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .accessibilityIdentifier("memoriesDone")
                    }
                }
        }
        .animation(.default, value: model.queue.count)
    }

    /// Where you live, and the scan's options, a tap away.
    private var options: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            NavigationLink {
                PlacesInPhotosView(model: model)
            } label: {
                Label("Places in your photos", systemImage: "globe.europe.africa")
            }
            .accessibilityIdentifier("memoriesPlaces")
            NavigationLink {
                PhotoCheckView(model: model)
            } label: {
                Label("Check a photo", systemImage: "photo.badge.magnifyingglass")
            }
            .accessibilityIdentifier("memoriesCheckPhoto")
            NavigationLink {
                WhereYouLiveView()
            } label: {
                Label("Where you live", systemImage: "house")
            }
            .accessibilityIdentifier("memoriesWhereYouLive")
            NavigationLink {
                PhotoMemoriesSettings()
            } label: {
                Label("Options", systemImage: "slider.horizontal.3")
            }
            .accessibilityIdentifier("memoriesOptions")
        }
        .typeToken(.body)
        .tint(Palette.brand.color)
        .padding(.horizontal, Spacing.large)
    }

    @ViewBuilder
    private var allowed: some View {
        if !model.queue.isEmpty {
            waiting
        }
        ScanProgressView(scanner: model.scanner) { model.start(repository: repository) }
        // Never silent: when there's nothing to deal with and nothing running, say so.
        if model.queue.isEmpty, !model.scanner.isRunning, model.scanner.phase != .paused {
            caughtUp
        }
    }

    /// Memories are waiting: they're in the Journal, one at a time.
    private var waiting: some View {
        memoriesPaper {
            Label(waitingLine, systemImage: "photo.stack")
                .typeToken(.headline)
                .foregroundStyle(Palette.textPrimary.color)
            Text("They're at the top of your Journal, one at a time, newest first, to keep or turn down.")
                .typeToken(.callout)
                .foregroundStyle(Palette.textSecondary.color)
            Button("Show me", systemImage: "arrow.down.forward") { dismiss() }
                .buttonStyle(.borderedProminent)
                .tint(Palette.brand.color)
                .accessibilityIdentifier("memoriesShowMe")
        }
        .accessibilityIdentifier("memoriesWaiting")
    }

    private var waitingLine: String {
        model.queue.count == 1 ? "1 memory waiting" : "\(model.queue.count.formatted()) memories waiting"
    }

    /// Photo access is off: say how to turn it on, rather than showing nothing.
    private var denied: some View {
        memoriesPaper {
            Text("Memories from your photos")
                .typeToken(.title)
                .foregroundStyle(Palette.textPrimary.color)
                .accessibilityAddTraits(.isHeader)
            Text("Artifacts can't read your photos, so it can't find your trips, cafés and films. You can allow it in Settings.")
                .typeToken(.callout)
                .foregroundStyle(Palette.textSecondary.color)
            #if os(iOS)
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Button("Open Settings", systemImage: "gearshape") { UIApplication.shared.open(url) }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.brand.color)
                        .accessibilityIdentifier("memoriesOpenSettings")
                }
            #endif
        }
        .accessibilityIdentifier("memoriesDenied")
    }

    /// Everything's been dealt with: how much was looked at, and a way to look again.
    private var caughtUp: some View {
        memoriesPaper {
            Label("All caught up", systemImage: "checkmark.seal")
                .typeToken(.headline)
                .foregroundStyle(Palette.textPrimary.color)
            Text(caughtUpLine)
                .typeToken(.caption)
                .foregroundStyle(Palette.textSecondary.color)
            Button("Look again", systemImage: "arrow.clockwise") { model.start(repository: repository) }
                .accessibilityIdentifier("memoriesLookAgain")
        }
        .accessibilityIdentifier("memoriesCaughtUp")
    }

    private var caughtUpLine: String {
        let looked = model.scanner.state.processed.count
        guard looked > 0 else { return "Nothing found yet. New photos are looked at when you open the Journal." }
        let kept = model.scanner.state.findings.filter { $0.status == .added }.count
        return "Looked through \(looked.formatted()) moments, \(kept) kept. New photos are looked at when you open the Journal."
    }

    private var invite: some View {
        memoriesPaper {
            Text("Memories from your photos")
                .typeToken(.title)
                .foregroundStyle(Palette.textPrimary.color)
                .accessibilityAddTraits(.isHeader)
            Text(
                """
                Artifacts can look through all your photos for trips, cafés, restaurants, flights and \
                films, and offer them to keep. It reads them on this phone; nothing is uploaded.
                """,
            )
            .typeToken(.callout)
            .foregroundStyle(Palette.textSecondary.color)
            Text(
                """
                A big library takes a while, from minutes to an hour. Keep using the app: it carries \
                on in the background, and again whenever your phone is charging. Memories appear in \
                your Journal as they're found, newest first.
                """,
            )
            .typeToken(.callout)
            .foregroundStyle(Palette.textSecondary.color)
            Button("Look through my photos", systemImage: "photo.on.rectangle.angled") {
                model.start(repository: repository)
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.brand.color)
            .accessibilityIdentifier("memoriesStart")
        }
    }
}

/// The Journal's photo-memories icon (#297): a photo stack, with how many memories are waiting,
/// or a dot while it's looking and none are yet. No animation: ambient motion never lets the app
/// rest.
struct MemoriesButton: View {
    let model: MemoriesModel
    let action: () -> Void

    private var waiting: Int {
        model.needsHome || model.phase != .allowed ? 0 : model.queue.count
    }

    /// Something wants a look: the question of where you live, or the invitation.
    private var asks: Bool {
        model.needsHome || model.phase == .invite
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: "photo.stack")
                .overlay(alignment: .topTrailing) { badge }
        }
        .accessibilityLabel("Photo memories")
        .accessibilityValue(accessibilityValue)
        .accessibilityIdentifier("memoriesButton")
    }

    @ViewBuilder
    private var badge: some View {
        if waiting > 0 {
            Text(waiting > 99 ? "99+" : "\(waiting)")
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .frame(minWidth: 16, minHeight: 16)
                .background(Palette.brand.color, in: Capsule())
                .offset(x: 10, y: -8)
                .fixedSize()
        } else if asks || model.scanner.isRunning {
            Circle()
                .fill(Palette.brand.color)
                .frame(width: 8, height: 8)
                .offset(x: 4, y: -3)
        }
    }

    private var accessibilityValue: String {
        if waiting > 0 {
            return waiting == 1 ? "1 memory waiting" : "\(waiting) memories waiting"
        }
        if model.needsHome {
            return "Asks where you live"
        }
        if model.phase == .invite {
            return "Not started"
        }
        return model.scanner.isRunning ? "Looking through your photos" : ""
    }
}

/// Where do you live? Asked once, before any photo is offered as a trip (#275, #279).
private struct HomeQuestionCard: View {
    let onAnswer: (String) -> Void
    @State private var isPicking = false
    private let suggested = Locale.current.region.flatMap { CountryCatalog.shared.country(code: $0.identifier) }

    var body: some View {
        memoriesPaper {
            Text("Where do you live?")
                .typeToken(.title)
                .foregroundStyle(Palette.textPrimary.color)
                .accessibilityAddTraits(.isHeader)
            Text("So trips are trips: photos taken at home are never offered as visits. You can change it in Settings.")
                .typeToken(.callout)
                .foregroundStyle(Palette.textSecondary.color)
            HStack {
                if let suggested {
                    Button("\(suggested.flag) \(suggested.name)") { onAnswer(suggested.code) }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.brand.color)
                        .accessibilityIdentifier("homeSuggested")
                }
                Button(suggested == nil ? "Choose" : "Somewhere else") { isPicking = true }
                    .accessibilityIdentifier("homeSomewhereElse")
            }
        }
        .sheet(isPresented: $isPicking) {
            NavigationStack {
                HomeCountryPicker { onAnswer($0.code) }
            }
        }
    }
}

/// Where the scan has got to, with Pause and Resume (#290). Hidden once everything's been looked
/// at and there's nothing new.
private struct ScanProgressView: View {
    let scanner: MemoryScanner
    let resume: () -> Void

    var body: some View {
        switch scanner.phase {
        case .idle, .denied, .finished:
            EmptyView()
        case .reading:
            row {
                ProgressView("Counting your photos…")
                    .typeToken(.callout)
            }
        case .scanning, .paused:
            row {
                ProgressView(value: scanner.state.progress) {
                    Text("Looking through your photos")
                        .typeToken(.callout)
                        .foregroundStyle(Palette.textPrimary.color)
                } currentValueLabel: {
                    Text("\(scanner.state.processed.count.formatted()) of \(scanner.state.total.formatted()) moments")
                        .typeToken(.caption)
                        .foregroundStyle(Palette.textSecondary.color)
                }
                .tint(Palette.brand.color)
                Text(
                    scanner.phase == .paused
                        ? "Paused. It carries on when you resume, and while your phone is charging."
                        : "Keep using the app. It carries on in the background while your phone is charging.",
                )
                .typeToken(.caption)
                .foregroundStyle(Palette.textSecondary.color)
                if scanner.phase == .scanning, let activity = scanner.activity {
                    // What it's doing right now (#337).
                    Label(activity.words, systemImage: "ellipsis.circle")
                        .typeToken(.caption)
                        .foregroundStyle(Palette.brand.color)
                        .contentTransition(.opacity)
                        .accessibilityIdentifier("scanActivity")
                }
                if scanner.phase == .scanning {
                    Button("Pause", systemImage: "pause.circle") { scanner.pause() }
                        .accessibilityIdentifier("scanPause")
                } else {
                    Button("Resume", systemImage: "play.circle", action: resume)
                        .accessibilityIdentifier("scanResume")
                }
            }
        }
    }

    private func row(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            content()
        }
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface.color.opacity(0.6), in: RoundedRectangle(cornerRadius: Radius.medium))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("scanProgress")
    }
}
