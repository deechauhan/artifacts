import DesignSystem
import Foundation
import FoundationModels
import Geo
import Model
import Ranking
import Storage
import SwiftData
import SwiftUI

/// Ask your Artifacts (#317): a question in plain words ("cafés I loved in Spain", "films with
/// Asha last year", "where did I eat in Tokyo") read by Apple's on-device model into a filter,
/// shown as chips you can take off. The filter is applied to your keepsakes here, so an answer is
/// only ever things you've kept. Nothing leaves the phone.
struct AskQuery: Equatable {
    var kinds: Set<CollectionKind> = []
    /// ISO codes.
    var countries: Set<String> = []
    /// A city or area, matched against places' names and addresses.
    var place = ""
    var people: [String] = []
    var tags: [String] = []
    var fromYear: Int?
    var toYear: Int?
    var loved = false

    var isEmpty: Bool {
        self == AskQuery()
    }

    /// What it understood, as chips: (id to remove it, words).
    var chips: [(id: String, title: String)] {
        var chips: [(String, String)] = kinds.sorted { $0.rawValue < $1.rawValue }
            .map { ("kind:\($0.rawValue)", AskWords.kind($0)) }
        chips += countries.sorted().map { code in (
            "country:\(code)",
            CountryCatalog.shared.country(code: code).map { "\($0.flag) \($0.name)" } ?? code,
        ) }
        if !place.isEmpty {
            chips.append(("place", "in \(place)"))
        }
        chips += people.map { ("person:\($0)", "with \($0)") }
        chips += tags.map { ("tag:\($0)", "#\($0)") }
        if let years = AskWords.years(from: fromYear, to: toYear) {
            chips.append(("years", years))
        }
        if loved {
            chips.append(("loved", "loved"))
        }
        return chips
    }

    mutating func remove(_ chip: String) {
        switch chip {
        case "place": place = ""
        case "years": fromYear = nil
            toYear = nil
        case "loved": loved = false
        default:
            let (kind, value) = (chip.prefix { $0 != ":" }, String(chip.drop { $0 != ":" }.dropFirst()))
            switch kind {
            case "kind": CollectionKind(rawValue: value).map { _ = kinds.remove($0) }
            case "country": countries.remove(value)
            case "person": people.removeAll { $0 == value }
            case "tag": tags.removeAll { $0 == value }
            default: break
            }
        }
    }

    /// The items that answer it: of the right kind and place, with an entry that matches.
    func answer(
        in items: [Item],
        ranking: (ExperienceCollection) -> [Item] = { _ in [] },
        calendar: Calendar = .current,
    ) -> [Item] {
        items.filter { item in
            guard let collection = item.collection, !collection.isHidden else { return false }
            if !kinds.isEmpty, !kinds.contains(collection.kind) {
                return false
            }
            if !countries.isEmpty, !countries.contains(item.countryCode?.uppercased() ?? "") {
                return false
            }
            if !place.isEmpty, !(item.name.localizedStandardContains(place)
                || (item.placeAddress ?? "").localizedStandardContains(place))
            {
                return false
            }
            if loved, !isLoved(item, ranking: ranking(collection)) {
                return false
            }
            return (item.entries ?? []).contains { matches($0, calendar: calendar) }
        }
        .sorted { ($0.entries?.map(\.date).max() ?? .distantPast) > ($1.entries?.map(\.date).max() ?? .distantPast) }
    }

    private func matches(_ entry: Entry, calendar: Calendar) -> Bool {
        let year = calendar.component(.year, from: entry.date)
        if let fromYear, year < fromYear {
            return false
        }
        if let toYear, year > toYear {
            return false
        }
        let names = (entry.people ?? []).map(\.name)
        if !people.allSatisfy({ person in names.contains { $0.localizedStandardContains(person) } }) {
            return false
        }
        let entryTags = (entry.tags ?? []).map(\.name)
        return tags.allSatisfy { tag in entryTags.contains { $0.localizedStandardContains(tag) } }
    }

    /// Loved: rated 4 or more, or among the top three of a ranked drawer.
    private func isLoved(_ item: Item, ranking: [Item]) -> Bool {
        if (item.entries ?? []).contains(where: { ($0.rating ?? 0) >= 4 }) {
            return true
        }
        return ranking.prefix(3).contains { $0.id == item.id }
    }
}

enum AskArtifacts {
    @Generable
    enum Kind: String {
        case cafe, restaurant, country, city, flight, film
    }

    @Generable
    struct Question {
        @Guide(description: "Which kinds of things they ask about; empty for anything")
        var kinds: [Kind]
        @Guide(description: "Countries named in the question, in English")
        var countries: [String]
        @Guide(description: "A city, town or area named in the question (not a country), else empty")
        var place: String
        @Guide(description: "People they were with, as written")
        var people: [String]
        @Guide(description: "Tags or moods asked for, like rooftop, brunch or rainy day; empty if none")
        var tags: [String]
        @Guide(description: "The first year asked about, worked out from today's year, or 0")
        var fromYear: Int
        @Guide(description: "The last year asked about, or 0")
        var toYear: Int
        @Guide(description: "Whether they only want ones they loved, liked most or rated highly")
        var loved: Bool
    }

    static var isAvailable: Bool {
        ModelJudge.isAvailable
    }

    /// Whether a search reads as a question worth asking (three or more words).
    static func isQuestion(_ text: String) -> Bool {
        text.split(whereSeparator: \.isWhitespace).count >= 3
    }

    static let instructions = """
    You read a question someone asks about their own private journal of cafés, restaurants, countries, \
    cities, flights and films, and say what it asks for. Only what the question says; never guess names.
    """

    @MainActor
    static func read(_ question: String, now: Date = .now) async -> AskQuery? {
        guard isAvailable else { return nil }
        let year = Calendar.current.component(.year, from: now)
        let session = LanguageModelSession(instructions: instructions)
        let prompt = "This year is \(year).\nQuestion: \(question)"
        guard let reading = try? await session.respond(to: prompt, generating: Question.self).content else { return nil }
        return query(from: reading, question: question, thisYear: year)
    }

    /// The model's reading as a filter, keeping only what the question holds.
    static func query(from reading: Question, question: String, thisYear: Int) -> AskQuery {
        let asked = question.lowercased()
        var query = AskQuery()
        query.kinds = Set(reading.kinds.map { kind in
            switch kind {
            case .cafe: .cafes
            case .restaurant: .restaurants
            case .country: .countries
            case .city: .cities
            case .flight: .airlines
            case .film: .films
            }
        })
        query.countries = Set(reading.countries.compactMap { name in
            CountryCatalog.shared.search(name).first
                .flatMap { asked.contains($0.name.lowercased()) || asked.contains(name.lowercased()) ? $0.code : nil }
        })
        let place = reading.place.trimmingCharacters(in: .whitespaces)
        query.place = asked.contains(place.lowercased()) ? place : ""
        query.people = reading.people.filter { !$0.isEmpty && asked.contains($0.lowercased()) }
        query.tags = reading.tags.map { $0.lowercased() }.filter { !$0.isEmpty && asked.contains($0) }
        let years = 1900 ... thisYear
        query.fromYear = years.contains(reading.fromYear) ? reading.fromYear : nil
        query.toYear = years.contains(reading.toYear) ? reading.toYear : query.fromYear
        query.loved = reading.loved
        return query
    }
}

enum AskWords {
    static func kind(_ kind: CollectionKind) -> String {
        switch kind {
        case .cafes: "cafés"
        case .restaurants: "restaurants"
        case .countries: "countries"
        case .cities: "cities"
        case .airlines: "flights"
        case .films: "films"
        case .custom: "your own"
        }
    }

    static func years(from first: Int?, to last: Int?) -> String? {
        switch (first, last) {
        case let (first?, last?) where first == last: "in \(first)"
        case let (first?, last?): "\(first)–\(last)"
        case let (first?, nil): "since \(first)"
        case let (nil, last?): "until \(last)"
        default: nil
        }
    }
}

/// The Ask card at the top of the Journal's search (#317).
struct AskCard: View {
    let question: String
    @Query private var items: [Item]
    @Environment(\.modelContext) private var context
    @State private var query: AskQuery?
    @State private var asking = false
    @State private var failed = false

    private var answers: [Item] {
        guard let query else { return [] }
        let repository = Repository(context: context)
        return query.answer(in: items, ranking: { repository.ranking(of: $0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            if let query {
                understood(query)
                let answers = answers
                if answers.isEmpty {
                    Text("Nothing you've kept matches that.")
                        .typeToken(.callout)
                        .foregroundStyle(Palette.textSecondary.color)
                } else {
                    ForEach(answers) { item in
                        NavigationLink {
                            ItemDetailScreen(item: item)
                        } label: {
                            AskAnswerRow(item: item)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("askAnswer")
                    }
                }
            } else {
                Button {
                    ask()
                } label: {
                    HStack {
                        Label("Ask your Artifacts", systemImage: "sparkles")
                            .typeToken(.headline)
                        Spacer()
                        if asking {
                            ProgressView()
                        }
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.brand.color)
                .disabled(asking)
                .accessibilityIdentifier("askButton")
                if failed {
                    Text("Couldn't make that question out.")
                        .typeToken(.caption)
                        .foregroundStyle(Palette.textSecondary.color)
                }
            }
        }
        .padding(Spacing.large)
        .background(Palette.surface.color, in: RoundedRectangle(cornerRadius: Radius.medium))
        .onChange(of: question) {
            query = nil
            failed = false
        }
    }

    private func understood(_ query: AskQuery) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(query.isEmpty ? "Everything you've kept" : "Kept things")
                .typeToken(.caption)
                .foregroundStyle(Palette.textSecondary.color)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.small) {
                    ForEach(query.chips, id: \.id) { chip in
                        Button {
                            self.query?.remove(chip.id)
                        } label: {
                            Label(chip.title, systemImage: "xmark")
                                .labelStyle(TrailingIconLabel())
                        }
                        .buttonStyle(.bordered)
                        .tint(Palette.brand.color)
                        .accessibilityLabel("\(chip.title), remove")
                        .accessibilityIdentifier("askChip")
                    }
                }
            }
        }
    }

    private func ask() {
        asking = true
        failed = false
        Task { @MainActor in
            let read = await AskArtifacts.read(question)
            asking = false
            if let read {
                query = read
            } else {
                failed = true
            }
        }
    }
}

/// Text, then a small icon.
private struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon.imageScale(.small)
        }
    }
}

private struct AskAnswerRow: View {
    let item: Item

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(item.name)
                    .typeToken(.body)
                    .foregroundStyle(Palette.textPrimary.color)
                if let collection = item.collection {
                    Text(collection.name)
                        .typeToken(.caption)
                        .foregroundStyle(collection.accent.token.color)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.textSecondary.color)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Spacing.xs)
        .accessibilityElement(children: .combine)
    }
}
