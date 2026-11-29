import CoreGraphics
import DesignSystem
import Foundation
import ImageIO
import SwiftUI
import Vision

/// Tags from photos (#319): what an entry's photos show, read by Vision on the phone, offered as
/// a few plain tags ("brunch", "seaside", "live music") to add with a tap. Only labels with a
/// clear, human tag are used; turning one down means it's never offered again.
enum PhotoTags {
    /// Vision's labels (its identifiers) and the tag each stands for.
    static let tagsForLabels: [String: String] = [
        "coffee": "coffee", "cappuccino": "coffee", "latte": "coffee", "espresso": "coffee",
        "tea": "tea", "cake": "cake", "pastry": "pastries", "croissant": "pastries", "dessert": "dessert",
        "ice_cream": "ice cream", "pancake": "brunch", "eggs_benedict": "brunch", "brunch": "brunch",
        "pizza": "pizza", "sushi": "sushi", "ramen": "ramen", "noodle": "noodles", "burger": "burgers",
        "seafood": "seafood", "steak": "steak", "salad": "salad", "taco": "tacos", "curry": "curry",
        "wine": "wine", "wineglass": "wine", "beer": "beer", "cocktail": "cocktails",
        "beach": "seaside", "ocean": "seaside", "seashore": "seaside", "lake": "lakeside",
        "mountain": "mountains", "snow": "snow", "forest": "woods", "garden": "garden", "park": "park",
        "sunset_sunrise": "sunset", "sunset": "sunset", "night_sky": "night", "rooftop": "rooftop",
        "skyline": "city views", "bridge": "bridges", "castle": "castles", "cathedral": "cathedrals",
        "museum": "museums", "art": "art", "concert": "live music", "stage": "live music", "crowd": "busy",
        "dog": "dogs", "cat": "cats", "baby": "family", "candle": "candlelit", "fireplace": "cosy",
        "boat": "boats", "train": "trains", "aircraft": "flying", "airplane": "flying", "bicycle": "cycling",
    ]
    /// How sure Vision must be.
    static let confidence: Float = 0.3
    /// The most suggested at once.
    static let limit = 4
    static let turnedDownKey = "photoTags.turnedDown"

    /// Tags never to offer again.
    static var turnedDown: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: turnedDownKey) ?? [])
    }

    static func turnDown(_ tag: String) {
        UserDefaults.standard.set(Array(turnedDown.union([tag])).sorted(), forKey: turnedDownKey)
    }

    /// The tags Vision's labels stand for, the surest first, without repeats, ones already on
    /// the entry, or ones turned down.
    static func tags(
        from labels: [String: Float],
        excluding existing: Set<String>,
        turnedDown: Set<String> = turnedDown,
    ) -> [String] {
        var seen = Set<String>()
        return labels
            .filter { $0.value >= confidence }
            .sorted { $0.value > $1.value }
            .compactMap { tagsForLabels[$0.key] }
            .filter { !existing.contains($0) && !turnedDown.contains($0) && seen.insert($0).inserted }
            .prefix(limit)
            .map(\.self)
    }

    /// What Vision sees in these pictures: each label's best confidence across them.
    static func labels(in pictures: [Data]) async -> [String: Float] {
        var labels: [String: Float] = [:]
        for data in pictures {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let observations = try? await ClassifyImageRequest().perform(on: image)
            else { continue }
            for observation in observations {
                labels[observation.identifier] = max(labels[observation.identifier] ?? 0, observation.confidence)
            }
        }
        return labels
    }
}

/// Suggested tags under an entry's tags (#319): tap to add, press and hold to never see it again.
struct PhotoTagSuggestions: View {
    /// The entry's photos (thumbnails are plenty for Vision).
    let pictures: [Data]
    @Binding var tags: [String]
    @State private var labels: [String: Float] = [:]
    @State private var dismissed: Set<String> = []

    private var suggestions: [String] {
        PhotoTags.tags(
            from: labels,
            excluding: Set(tags.map { $0.lowercased() }),
            turnedDown: PhotoTags.turnedDown.union(dismissed),
        )
    }

    var body: some View {
        Group {
            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Label("From your photos", systemImage: "sparkles")
                        .typeToken(.caption)
                        .foregroundStyle(Palette.textSecondary.color)
                    HStack(spacing: Spacing.small) {
                        ForEach(suggestions, id: \.self) { tag in
                            Button("+ \(tag)") { tags.append(tag) }
                                .buttonStyle(.bordered)
                                .tint(Palette.brand.color)
                                .contextMenu {
                                    Button("Don't suggest \u{201C}\(tag)\u{201D} again", systemImage: "eye.slash") {
                                        PhotoTags.turnDown(tag)
                                        dismissed.insert(tag)
                                    }
                                }
                                .accessibilityLabel("Add tag \(tag)")
                                .accessibilityAction(named: "Don't suggest again") {
                                    PhotoTags.turnDown(tag)
                                    dismissed.insert(tag)
                                }
                                .accessibilityIdentifier("suggestedTag-\(tag)")
                        }
                    }
                }
            }
        }
        .task(id: pictures.count) {
            labels = await PhotoTags.labels(in: pictures)
        }
    }
}
