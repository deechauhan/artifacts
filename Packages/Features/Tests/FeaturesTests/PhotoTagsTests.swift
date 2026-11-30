import Testing
@testable import Features

/// Tags from photos (#319): Vision's labels become a few plain tags.
struct PhotoTagsTests {
    @Test func theSurestLabelsBecomeTagsWithoutRepeats() {
        let labels: [String: Float] = ["latte": 0.9, "coffee": 0.8, "beach": 0.6, "structure": 0.95, "cake": 0.2]
        // A latte and coffee are one tag; "structure" has no tag; the cake isn't sure enough.
        #expect(PhotoTags.tags(from: labels, excluding: [], turnedDown: []) == ["coffee", "seaside"])
    }

    @Test func tagsAlreadyThereOrTurnedDownArentOffered() {
        let labels: [String: Float] = ["latte": 0.9, "beach": 0.6, "sunset": 0.5]
        #expect(PhotoTags.tags(from: labels, excluding: ["coffee"], turnedDown: ["seaside"]) == ["sunset"])
    }

    @Test func atMostAFewAtOnce() {
        let labels: [String: Float] = ["pizza": 0.9, "beer": 0.8, "wine": 0.7, "dog": 0.6, "boat": 0.5, "snow": 0.4]
        #expect(PhotoTags.tags(from: labels, excluding: [], turnedDown: []).count == PhotoTags.limit)
    }
}
