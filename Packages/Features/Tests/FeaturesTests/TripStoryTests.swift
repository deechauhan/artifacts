import Foundation
import Model
import Testing
@testable import Features

/// Trip stories (#318): never naming what the trip doesn't hold, and kept by trip.
struct TripStoryTests {
    @Test func aStoryMayOnlyNameWhatTheTripHolds() {
        let evidence = "Trip: Portugal\nCafés: Café A Brasileira; tags: pastries\nCafés: Majestic Café; with Asha"
        #expect(TripStory.grounded(
            "Five days in Portugal: pastries at A Brasileira and coffee with Asha at the Majestic.",
            in: evidence,
        ))
        // Lisbon and Sam aren't in the trip.
        #expect(!TripStory.grounded("A week in Lisbon with Sam.", in: evidence))
        #expect(!TripStory.grounded("", in: evidence))
    }

    @Test func storiesAreKeptByTrip() throws {
        let defaults = try #require(UserDefaults(suiteName: "trip-stories-\(UUID().uuidString)"))
        let stories = TripStories(defaults: defaults)
        let trip = UUID()
        #expect(stories.story(for: trip) == nil)
        stories.set("A week of pastries.", for: trip)
        #expect(stories.story(for: trip) == "A week of pastries.")
        stories.set(nil, for: trip)
        #expect(stories.story(for: trip) == nil)
    }
}
