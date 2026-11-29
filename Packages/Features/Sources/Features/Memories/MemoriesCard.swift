import DesignSystem
import Geo
import Model
import Storage
import SwiftUI

/// "From your photos", at the top of the Journal (#279): where you live first, then an invitation
/// to look through your photos, then what it found, one at a time, to keep or turn down.
struct MemoriesCard: View {
    @Environment(\.modelContext) private var context
    @State private var model = MemoriesModel()

    private var repository: Repository {
        Repository(context: context)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            if model.needsHome {
                HomeQuestionCard { model.setHome(countryCode: $0, repository: repository) }
            } else {
                switch model.phase {
                case .invite:
                    invite
                case .denied:
                    denied
                case .allowed:
                    if let memory = model.current {
                        MemoryView(memory: memory, remaining: model.queue.count, model: model, repository: repository)
                            .id(memory.id)
                            .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .leading).combined(with: .opacity)))
                    }
                    ScanProgressView(scanner: model.scanner) { model.start(repository: repository) }
                    // Never silent: when there's nothing to deal with and nothing running, say so.
                    if model.current == nil, !model.scanner.isRunning, model.scanner.phase != .paused {
                        caughtUp
                    }
                }
            }
        }
        .animation(.default, value: model.queue.map(\.id))
        .task(id: model.needsHome) {
            guard !model.needsHome else { return }
            await model.resumeIfNeeded(repository: repository)
        }
    }

    /// Photo access is off: say how to turn it on, rather than showing nothing.
    private var denied: some View {
        card {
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
        card {
            Label("From your photos: all caught up", systemImage: "checkmark.seal")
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
        card {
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
                on in the background, and again whenever your phone is charging. Memories appear here \
                as they're found, newest first.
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

/// The paper card everything here sits on.
private func card(@ViewBuilder _ content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: Spacing.medium) {
        content()
    }
    .padding(Spacing.large)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Palette.surface.color, in: RoundedRectangle(cornerRadius: Radius.medium))
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("memoriesCard")
}

/// Where do you live? Asked once, before any photo is offered as a trip (#275, #279).
private struct HomeQuestionCard: View {
    let onAnswer: (String) -> Void
    @State private var isPicking = false
    private let suggested = Locale.current.region.flatMap { CountryCatalog.shared.country(code: $0.identifier) }

    var body: some View {
        card {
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

/// One memory: its photos, what it is, why, and Keep or Not this.
private struct MemoryView: View {
    let memory: Memory
    let remaining: Int
    let model: MemoriesModel
    let repository: Repository
    @State private var thumbnails: [Data] = []
    @State private var name = ""
    /// The city a trip was in, once Apple Maps has named it (#277).
    @State private var city: String?

    /// A trip to a country that's already stamped: "another trip", adding an entry, not a stamp.
    private var isRepeat: Bool {
        guard case let .trip(visit) = memory, let code = visit.countryCode else { return false }
        return repository.isStamped(countryCode: code)
    }

    private var needsName: Bool {
        if case let .moment(finding) = memory {
            return finding.verdict?.name == nil
        }
        return false
    }

    var body: some View {
        card {
            HStack {
                Text("From your photos")
                    .typeToken(.ticketLabel)
                    .foregroundStyle(Palette.textSecondary.color)
                Spacer()
                Text("\(remaining) to go")
                    .typeToken(.caption)
                    .foregroundStyle(Palette.textSecondary.color)
            }
            if !thumbnails.isEmpty {
                HStack(spacing: Spacing.small) {
                    ForEach(Array(thumbnails.enumerated()), id: \.offset) { index, data in
                        PhotoThumbnail(id: "\(memory.id)-\(index)", data: data).image
                            .resizable()
                            .scaledToFill()
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                    }
                }
                .accessibilityHidden(true)
            }
            Text(MemoryText.title(memory, isRepeat: isRepeat, city: city))
                .typeToken(.title)
                .foregroundStyle(Palette.textPrimary.color)
                .accessibilityIdentifier("memoryTitle")
            Text(MemoryText.detail(memory))
                .typeToken(.callout)
                .foregroundStyle(Palette.textSecondary.color)
            if needsName {
                TextField("What was it called?", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("memoryName")
            }
            HStack {
                Button("Keep", systemImage: "checkmark") {
                    model.keep(memory, named: needsName ? name : nil, city: city, repository: repository)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.brand.color)
                .disabled(needsName && name.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("memoryKeep")
                Spacer()
                Menu {
                    Button("Not this one", systemImage: "xmark") { model.notThis(memory, repository: repository) }
                    if case let .trip(visit) = memory, let name = visit.countryName {
                        Button("Never suggest trips to \(name)", systemImage: "nosign") {
                            model.neverSuggest(countryOf: visit, repository: repository)
                        }
                        .accessibilityIdentifier("memoryNeverCountry")
                    }
                } label: {
                    Label("Not this", systemImage: "xmark")
                } primaryAction: {
                    model.notThis(memory, repository: repository)
                }
                .foregroundStyle(Palette.textSecondary.color)
                .accessibilityIdentifier("memoryNotThis")
            }
        }
        .task {
            thumbnails = await SystemPhotoLibrary().thumbnails(for: memory.sampleIDs)
        }
        .task(id: memory.id) {
            if case let .trip(visit) = memory {
                city = await CityNamer.city(at: visit.centre)
            }
        }
    }
}

/// The words for a memory.
enum MemoryText {
    static func title(_ memory: Memory, isRepeat: Bool = false, city: String? = nil) -> String {
        switch memory {
        case let .trip(visit):
            let flag = visit.countryCode.flatMap { CountryCatalog.shared.country(code: $0)?.flag } ?? ""
            let country = visit.countryName ?? "somewhere"
            // "A trip to Lisbon, 🇵🇹 Portugal"; a city that is the country's own name isn't said twice.
            let place = city.flatMap { $0 == country ? nil : "\($0), " } ?? ""
            return "\(isRepeat ? "Another trip" : "A trip") to \(place)\(flag) \(country)"
        case let .moment(finding):
            guard let guess = finding.verdict else { return "Something to keep?" }
            let kind = switch guess.kind {
            case .cafes: "A café"
            case .restaurants: "A restaurant"
            case .airlines: "A flight"
            case .films: "A film"
            default: "Something"
            }
            return guess.name.map { "\(kind): \($0)" } ?? "\(kind)?"
        }
    }

    static func detail(_ memory: Memory) -> String {
        switch memory {
        case let .trip(visit):
            return "\(BackfillText.dates(start: visit.start, end: visit.end)) · \(visit.photoCount) photos"
        case let .moment(finding):
            let when = finding.moment.start.formatted(date: .abbreviated, time: .shortened)
            let why = finding.verdict?.reasons.first ?? ""
            return [when, why].filter { !$0.isEmpty }.joined(separator: " · ")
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
