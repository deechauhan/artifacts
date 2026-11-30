import DesignSystem
import Model
import Storage
import SwiftUI

/// Labs: "Find keepsakes in my photos" (#267). A spike, kept behind Settings → Photos: it looks
/// through recent photos and shows every moment it thinks is a café, restaurant, flight or film,
/// with why (what the photos show, any text, what's nearby, and what Apple Intelligence made of
/// it), to add in a tap or dismiss. Nothing is added without a tap, and nothing leaves the phone
/// except a point on the map when it asks MapKit what's nearby.
struct PhotoInsightView: View {
    @Environment(\.modelContext) private var context
    @State private var insight = PhotoInsight()
    @State private var scan: Task<Void, Never>?

    var body: some View {
        List {
            Section {
                Text(
                    """
                    Looks at your recent photos on this phone: what each one shows and any words in \
                    it, and, for a likely coffee, meal, flight or film, which places are nearby. \
                    Nothing is uploaded; only a point on the map goes to Apple Maps. Nothing is \
                    added until you tap Add.
                    """,
                )
                .typeToken(.callout)
                .foregroundStyle(Palette.textSecondary.color)
                LabeledContent("Apple Intelligence", value: ModelJudge.unavailableReason ?? "On, used to judge")
                    .accessibilityIdentifier("insightModelStatus")
            } header: {
                Text("Labs")
            }
            controls
            if insight.phase == .looking || insight.phase == .finished {
                summary
            }
            ForEach(insight.findings) { finding in
                FindingRow(finding: finding, insight: insight, repository: Repository(context: context))
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background.color)
        .navigationTitle("Keepsakes in photos")
        .onDisappear {
            insight.stop()
            scan?.cancel()
        }
    }

    private var controls: some View {
        Section {
            switch insight.phase {
            case .idle, .finished:
                Picker("Look back", selection: $insight.days) {
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("A year").tag(365)
                    Text("Everything").tag(PhotoInsight.everything)
                }
                .accessibilityIdentifier("insightLookBack")
                if insight.days == PhotoInsight.everything {
                    Text(
                        """
                        Every photo and video you have: a big library takes a while, and this page has \
                        to stay open. Photo memories in the Journal looks through everything in the \
                        background.
                        """,
                    )
                    .typeToken(.caption)
                    .foregroundStyle(Palette.textSecondary.color)
                }
                Button("Look through my photos", systemImage: "sparkle.magnifyingglass") {
                    scan = Task { await insight.run() }
                }
                .accessibilityIdentifier("insightRunButton")
            case .reading:
                ProgressView("Reading your library…")
            case .looking:
                ProgressView(value: insight.progress) {
                    Text("Moment \(insight.looked) of \(insight.total)")
                } currentValueLabel: {
                    // What it's doing right now (#337).
                    Text(insight.activity?.words ?? " ")
                }
                Button("Stop", systemImage: "stop.circle") { insight.stop() }
            case .denied:
                Text("Artifacts can't read your photos. You can allow it in Settings.")
                    .foregroundStyle(Palette.textSecondary.color)
            }
        }
    }

    private var summary: some View {
        Section("So far") {
            LabeledContent("Moments looked at", value: "\(insight.looked) of \(insight.total)")
            LabeledContent("Worth keeping", value: "\(insight.findings.count)")
            LabeledContent("Nothing to keep", value: "\(insight.nothing)")
            LabeledContent("Read from iCloud", value: "\(insight.fromICloud)")
            LabeledContent("Couldn't be read", value: "\(insight.offPhone)")
            LabeledContent("Asked Apple Maps / the model", value: "\(insight.placeLookups) / \(insight.modelCalls)")
            LabeledContent("Time", value: insight.elapsed.formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))
        }
        .accessibilityIdentifier("insightSummary")
    }
}

/// One finding: its photo, what it's guessed to be, why, and Add or Not this.
private struct FindingRow: View {
    let finding: InsightFinding
    let insight: PhotoInsight
    let repository: Repository
    @State private var name = ""
    @State private var thumbnail: Data?
    @State private var showsWhy = false

    private var guess: MomentGuess? {
        finding.verdict ?? finding.rules
    }

    var body: some View {
        Section {
            HStack(alignment: .top, spacing: Spacing.medium) {
                picture
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(headline)
                        .typeToken(.headline)
                        .foregroundStyle(Palette.textPrimary.color)
                    Text(finding.moment.start.formatted(date: .abbreviated, time: .shortened))
                        .typeToken(.caption)
                        .foregroundStyle(Palette.textSecondary.color)
                    if finding.modelAsked, finding.model == nil {
                        Text("Apple Intelligence thinks it's nothing")
                            .typeToken(.caption)
                            .foregroundStyle(Palette.textSecondary.color)
                    }
                }
            }
            DisclosureGroup("Why", isExpanded: $showsWhy) {
                why
            }
            actions
        }
        .task { await loadThumbnail() }
        .onAppear { name = guess?.name ?? "" }
    }

    private var headline: String {
        guard let guess else { return "Nothing" }
        let kind = switch guess.kind {
        case .cafes: "Café"
        case .restaurants: "Restaurant"
        case .airlines: "Flight"
        case .films: "Film"
        default: "Something"
        }
        return "\(kind)\(guess.name.map { ": \($0)" } ?? "") · \(Int(guess.confidence * 100))%"
    }

    @ViewBuilder
    private var picture: some View {
        if let thumbnail {
            PhotoThumbnail(id: finding.id, data: thumbnail).image
                .resizable()
                .scaledToFill()
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                .accessibilityHidden(true)
        } else {
            RoundedRectangle(cornerRadius: Radius.small)
                .fill(Palette.separator.color)
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
        }
    }

    private var why: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            if let rules = finding.rules {
                detail("Rules", rules.reasons.joined(separator: " · "))
            }
            if let model = finding.model {
                detail("Model", model.reasons.joined(separator: " · "))
            }
            let labels = finding.evidence.labels(above: 0.2).prefix(8).map { "\($0.0) \(Int($0.1 * 100))%" }
            detail("Shows", labels.isEmpty ? "–" : labels.joined(separator: ", "))
            if !finding.evidence.text.isEmpty {
                detail("Text", String(finding.evidence.text.prefix(8).joined(separator: " | ").prefix(200)))
            }
            let places = finding.evidence.places.prefix(5).map { "\($0.name) (\($0.kind.rawValue), \(Int($0.metres)) m)" }
            detail("Nearby", places.isEmpty ? "Not looked up" : places.joined(separator: "; "))
            detail("Photos", "\(finding.moment.photoIDs.count)")
        }
        .textSelection(.enabled)
    }

    private func detail(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .typeToken(.ticketLabel)
                .foregroundStyle(Palette.textSecondary.color)
            Text(value)
                .typeToken(.caption)
                .foregroundStyle(Palette.textPrimary.color)
        }
    }

    @ViewBuilder
    private var actions: some View {
        switch finding.status {
        case .suggested:
            if guess != nil {
                TextField("Name", text: $name)
                    .accessibilityIdentifier("insightName")
                HStack {
                    Button("Add", systemImage: "plus.circle.fill") {
                        try? insight.add(finding, named: name.trimmingCharacters(in: .whitespaces), repository: repository)
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    Spacer()
                    Button("Not this", systemImage: "xmark.circle") {
                        insight.dismiss(finding)
                    }
                    .foregroundStyle(Palette.textSecondary.color)
                }
                .buttonStyle(.borderless)
            } else {
                Button("Not this", systemImage: "xmark.circle") { insight.dismiss(finding) }
            }
        case .added:
            Label("Added", systemImage: "checkmark.seal.fill")
                .foregroundStyle(Palette.brand.color)
        case .dismissed:
            Label("Dismissed", systemImage: "xmark")
                .foregroundStyle(Palette.textSecondary.color)
        }
    }

    private func loadThumbnail() async {
        guard thumbnail == nil, let first = finding.moment.samples(1).first else { return }
        thumbnail = await SystemPhotoLibrary().thumbnails(for: [first]).first
    }
}
