import DesignSystem
import Foundation
import FoundationModels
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
    You write one short, warm line for a trip in someone's private journal of things they savoured. \
    Use only what's listed: the trip's name, its days, and what they kept (places, films, notes, tags, \
    who with). Never add a place, a person or a detail that isn't there. No hashtags, no emoji.
    """

    static var isAvailable: Bool {
        ModelJudge.isAvailable
    }

    /// What the model is told about the trip.
    static func evidence(for trip: Trip) -> String {
        let entries = (trip.entries ?? []).sorted { $0.date < $1.date }
        var lines = ["Trip: \(trip.name)", "When: \(TripText.dates(start: trip.start, end: trip.end))"]
        for entry in entries {
            guard let item = entry.item else { continue }
            var parts = ["\(item.collection?.name ?? "Kept"): \(item.name)"]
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

    /// A line for the trip, or nil without the model, or if it named something not in the trip.
    @MainActor
    static func write(for trip: Trip) async -> String? {
        guard isAvailable else { return nil }
        let evidence = evidence(for: trip)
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
        Group {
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
