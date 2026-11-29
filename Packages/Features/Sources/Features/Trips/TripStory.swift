import DesignSystem
import Foundation
import FoundationModels
import Geo
import Model
import SwiftUI

/// Trip stories (#318): one warm line for a trip, written by Apple's on-device model from what you
/// kept on it ("Five days in Lisbon: three cafés, a tram and a sunset at Miradouro"). Kept on the
/// phone once written, to Rewrite or Edit. It never names anything the trip doesn't hold.
enum TripStory {
    @Generable
    struct Story {
        @Guide(description: """
        One warm sentence about the trip, under 25 words, in British English, past tense, naming only \
        places, people and things from the list
        """)
        var line: String
    }

    static let instructions = """
    You write one short, warm line for a trip in someone's private travel journal, like a caption \
    under a photo. Say how long the trip was and pick two or three highlights from the list, with the \
    city they were in when it's given, in this shape: "<N> days in <places>: <a highlight> in <city> \
    and <another> in <city>." Name only what's listed, and say only what the list says about it (a \
    café is "a café" or "a coffee", nothing more); never add a dish, a place, a person or a detail. \
    Don't list everything, and never mention notes, tags, films or people unless the list has them. \
    No hashtags, no emoji.
    """

    static var isAvailable: Bool {
        ModelJudge.isAvailable
    }

    /// What the model is told about the trip, with the city each place is in (Apple Maps), so it
    /// can say "Lisbon" without making it up.
    @MainActor
    static func evidence(for trip: Trip) async -> String {
        var cities: [UUID: String] = [:]
        for entry in trip.entries ?? [] {
            guard let item = entry.item, cities[item.id] == nil,
                  let latitude = item.latitude, let longitude = item.longitude,
                  let city = await CityNamer.city(at: GeoPoint(longitude: longitude, latitude: latitude))
            else { continue }
            cities[item.id] = city
        }
        return evidence(for: trip, cities: cities)
    }

    static func evidence(for trip: Trip, cities: [UUID: String]) -> String {
        let entries = (trip.entries ?? []).sorted { $0.date < $1.date }
        var lines = ["Trip: \(trip.name)", "When: \(TripText.dates(start: trip.start, end: trip.end))"]
        if let start = trip.start, let end = trip.end {
            let days = (Calendar.current.dateComponents([.day], from: start, to: end).day ?? 0) + 1
            lines.append("Days: \(max(days, 1))")
        }
        lines.append("What they kept:")
        for entry in entries {
            guard let item = entry.item else { continue }
            let kind = item.collection.map { TripStory.kind($0) } ?? "kept"
            let city = cities[item.id].map { " (in \($0))" } ?? ""
            var parts = ["- \(kind): \(item.name)\(city)"]
            if !entry.notes.isEmpty {
                parts.append("note: \(entry.notes)")
            }
            let tags = (entry.tags ?? []).map(\.name)
            if !tags.isEmpty {
                parts.append("tags: \(tags.joined(separator: ", "))")
            }
            let people = (entry.people ?? []).map(\.name)
            if !people.isEmpty {
                parts.append("with \(people.joined(separator: ", "))")
            }
            lines.append(parts.joined(separator: "; "))
        }
        return lines.joined(separator: "\n")
    }

    /// What a collection's things are, in a word the model reads naturally.
    static func kind(_ collection: ExperienceCollection) -> String {
        switch collection.kind {
        case .cafes: "café"
        case .restaurants: "restaurant"
        case .countries: "country"
        case .cities: "city"
        case .airlines: "flight with"
        case .films: "film"
        case .custom: collection.name.lowercased()
        }
    }

    /// A line for the trip, or nil without the model, or if it named something not in the trip.
    @MainActor
    static func write(for trip: Trip) async -> String? {
        guard isAvailable else { return nil }
        let evidence = await evidence(for: trip)
        let session = LanguageModelSession(instructions: instructions)
        guard let line = try? await session.respond(to: evidence, generating: Story.self).content.line else { return nil }
        let story = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return grounded(story, in: evidence) ? story : nil
    }

    /// Whether every name in `line` (a capitalised word after the first) is in `evidence`.
    static func grounded(_ line: String, in evidence: String) -> Bool {
        guard !line.isEmpty else { return false }
        let known = evidence.lowercased()
        let words = line.split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" }).dropFirst()
        let common: Set = ["I", "A", "The", "Five", "Four", "Three", "Two", "One", "Six", "Seven", "Days", "Day"]
        return words.allSatisfy { word in
            guard let first = word.first, first.isUppercase, !common.contains(String(word)) else { return true }
            return known.contains(word.lowercased())
        }
    }
}

/// Trip stories kept on the phone, by trip.
struct TripStories {
    private let defaults: UserDefaults
    private let key = "trip.stories"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func story(for trip: UUID) -> String? {
        (defaults.dictionary(forKey: key) as? [String: String])?[trip.uuidString]
    }

    func set(_ story: String?, for trip: UUID) {
        var all = (defaults.dictionary(forKey: key) as? [String: String]) ?? [:]
        all[trip.uuidString] = story
        defaults.set(all, forKey: key)
    }

    func reset() {
        defaults.removeObject(forKey: key)
    }
}

/// The story on a trip's page: written the first time (where the model is), with Rewrite and Edit.
struct TripStoryRow: View {
    let trip: Trip
    @State private var story: String?
    @State private var writing = false
    @State private var isEditing = false
    @State private var draft = ""

    var body: some View {
        // A stack that's always there, even before there's a story: a task on an empty view
        // never starts.
        VStack(alignment: .leading, spacing: 0) {
            if let story {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(story)
                        .font(.system(.body, design: .serif).italic())
                        .foregroundStyle(Palette.textPrimary.color)
                        .accessibilityIdentifier("tripStory")
                    HStack(spacing: Spacing.large) {
                        if TripStory.isAvailable {
                            Button("Rewrite", systemImage: "sparkles", action: write)
                                .disabled(writing)
                                .accessibilityIdentifier("tripStoryRewrite")
                        }
                        Button("Edit", systemImage: "pencil") {
                            draft = story
                            isEditing = true
                        }
                        .accessibilityIdentifier("tripStoryEdit")
                    }
                    .typeToken(.caption)
                    .buttonStyle(.borderless)
                    .tint(Palette.brand.color)
                }
            } else if writing {
                ProgressView("Writing its story…")
                    .typeToken(.caption)
            }
        }
        .task(id: trip.id) {
            story = TripStories().story(for: trip.id)
            if story == nil, TripStory.isAvailable, !(trip.entries ?? []).isEmpty {
                write()
            }
        }
        .alert("The trip's story", isPresented: $isEditing) {
            TextField("Story", text: $draft, axis: .vertical)
            Button("Save") { keep(draft.trimmingCharacters(in: .whitespacesAndNewlines)) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func write() {
        writing = true
        Task { @MainActor in
            if let line = await TripStory.write(for: trip) {
                keep(line)
            }
            writing = false
        }
    }

    private func keep(_ line: String) {
        story = line.isEmpty ? nil : line
        TripStories().set(story, for: trip.id)
    }
}
