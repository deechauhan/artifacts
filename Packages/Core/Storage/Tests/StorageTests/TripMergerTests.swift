import Foundation
import Geo
import Testing
@testable import Storage

struct TripMergerTests {
    private let calendar = Calendar(identifier: .gregorian)

    private func day(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12)) ?? .distantPast
    }

    private func visit(
        _ id: String, _ code: String?, from start: Date, to end: Date? = nil, photos: Int = 10, lat: Double = 38.7,
        lon: Double = -9.1,
    ) -> VisitCluster {
        VisitCluster(
            id: id, start: start, end: end ?? start, centre: GeoPoint(longitude: lon, latitude: lat), photoCount: photos,
            sampleIDs: ["\(id)-a", "\(id)-b"], countryCode: code, countryName: code,
        )
    }

    @Test func aWeekWithGapsIsOneTrip() {
        let trips = TripMerger.merge([
            visit("lisbon1", "PT", from: day(6, 3), to: day(6, 4)),
            visit("sintra", "PT", from: day(6, 6)),
            visit("lisbon2", "PT", from: day(6, 8), to: day(6, 9)),
        ], calendar: calendar)
        #expect(trips.count == 1)
        #expect(trips[0].id == "lisbon1")
        #expect(trips[0].start == day(6, 3))
        #expect(trips[0].end == day(6, 9))
        #expect(trips[0].photoCount == 30)
    }

    @Test func aLongGapOrAnotherCountryStartsANewTrip() {
        let trips = TripMerger.merge([
            visit("june", "PT", from: day(6, 3)),
            visit("september", "PT", from: day(9, 3)),
            visit("madrid", "ES", from: day(9, 5)),
            visit("back", "PT", from: day(9, 7)),
        ], calendar: calendar)
        // June, September, then Madrid in between ends September's trip, and Portugal is a new one.
        #expect(trips.map(\.id) == ["june", "september", "madrid", "back"])
    }

    @Test func aVisitWithNoCountryNeverMerges() {
        let trips = TripMerger.merge([
            visit("at-sea1", nil, from: day(6, 3)), visit("at-sea2", nil, from: day(6, 4)),
        ], calendar: calendar)
        #expect(trips.count == 2)
    }

    @Test func anyOrderComesOutEarliestFirstAndTheSamplesStayFew() {
        let trips = TripMerger.merge([
            visit("b", "PT", from: day(6, 5)), visit("a", "PT", from: day(6, 3)), visit("c", "PT", from: day(6, 7)),
        ], calendar: calendar)
        #expect(trips.map(\.id) == ["a"])
        #expect(trips[0].sampleIDs.count <= VisitClusterer.sampleCount)
        #expect(trips[0].sampleIDs.first == "a-a")
    }

    @Test func theCentreIsWeightedByPhotos() {
        let trips = TripMerger.merge([
            visit("lots", "PT", from: day(6, 3), photos: 90, lat: 38.0),
            visit("few", "PT", from: day(6, 4), photos: 10, lat: 40.0),
        ], calendar: calendar)
        #expect(abs(trips[0].centre.latitude - 38.2) < 0.001)
    }
}
