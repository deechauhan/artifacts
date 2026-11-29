import DesignSystem
import Geo
import Model
import Storage
import SwiftUI

/// "From your photos", at the top of the Journal (#279, #297): only while memories are waiting,
/// one at a time, to keep or turn down. Where you live, the invitation and how the scan is going
/// live behind the Journal's photo-memories icon (`PhotoMemoriesSheet`), so the feed carries
/// nothing when there's nothing to deal with.
struct MemoriesCard: View {
    @Environment(\.modelContext) private var context
    let model: MemoriesModel

    var body: some View {
        Group {
            if !model.needsHome, model.phase == .allowed, let memory = model.current {
                MemoryView(memory: memory, remaining: model.queue.count, model: model, repository: Repository(context: context))
                    .id(memory.id)
                    .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .leading).combined(with: .opacity)))
            }
        }
        .animation(.default, value: model.queue.map(\.id))
    }
}

/// The paper card everything about photo memories sits on.
func memoriesPaper(@ViewBuilder _ content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: Spacing.medium) {
        content()
    }
    .padding(Spacing.large)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Palette.surface.color, in: RoundedRectangle(cornerRadius: Radius.medium))
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("memoriesCard")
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
        memoriesPaper {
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
