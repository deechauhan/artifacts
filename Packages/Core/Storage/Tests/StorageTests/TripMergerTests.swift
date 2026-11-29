import Foundation
import Geo
import Model
import SwiftData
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

struct TripMemberTests {
    private let calendar = Calendar(identifier: .gregorian)
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    @Test func aMergedTripKnowsEveryVisitItStandsFor() {
        func visit(_ id: String, _ days: Double) -> VisitCluster {
            VisitCluster(
                id: id, start: start.addingTimeInterval(days * 86400), end: start.addingTimeInterval(days * 86400),
                centre: GeoPoint(longitude: -9.1, latitude: 38.7), photoCount: 5, sampleIDs: [id], countryCode: "PT",
                countryName: "Portugal",
            )
        }
        let trips = TripMerger.merge([visit("a", 0), visit("b", 2), visit("c", 4)], calendar: calendar)
        #expect(trips.count == 1)
        #expect(trips[0].memberIDs == ["a", "b", "c"])
        #expect(visit("solo", 0).memberIDs == ["solo"])
    }
}

@MainActor
struct AwayFromHomeTests {
    private let calendar = Calendar(identifier: .gregorian)
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private let london = GeoPoint(longitude: -0.12, latitude: 51.5)
    private let edinburgh = GeoPoint(longitude: -3.19, latitude: 55.95)

    private func visit(_ id: String, _ code: String, at point: GeoPoint, days: Double, photos: Int = 10) -> VisitCluster {
        let date = start.addingTimeInterval(days * 86400)
        return VisitCluster(
            id: id, start: date, end: date, centre: point, photoCount: photos, sampleIDs: [id], countryCode: code,
            countryName: code,
        )
    }

    private func store() throws -> (ModelContainer, Repository) {
        let container = try ArtifactsStore.makeContainer(.inMemory)
        return (container, Repository(context: container.mainContext))
    }

    @Test func theHomeBaseIsWhereMostPhotosAre() {
        let visits = [
            visit("home1", "GB", at: london, days: 0, photos: 60), visit("home2", "GB", at: london, days: 5, photos: 40),
            visit("edinburgh", "GB", at: edinburgh, days: 9, photos: 20), visit(
                "lisbon",
                "PT",
                at: GeoPoint(longitude: -9.1, latitude: 38.7),
                days: 20,
            ),
        ]
        let base = HomeBase.centre(of: visits, in: "GB")
        #expect(base == london)
        #expect(HomeBase.centre(of: visits, in: "FR") == nil)
    }

    @Test func aWeekendInEdinburghIsATripWhenYouLiveInLondonButLondonLifeIsNot() throws {
        let (container, repository) = try store()
        defer { withExtendedLifetime(container) {} }
        let visits = [
            visit("home", "GB", at: london, days: 0, photos: 80), visit("edinburgh", "GB", at: edinburgh, days: 3),
        ]
        let home = HomeHistory([Home(countryCode: "GB")])

        // Without knowing where home is, the whole country is home.
        #expect(repository.pendingVisits(from: visits, handled: [], home: home).isEmpty)
        let base = HomeBase.centre(of: visits, in: "GB")
        let trips = repository.pendingVisits(from: visits, handled: [], home: home, homeBase: base)
        #expect(trips.map(\.id) == ["edinburgh"])
    }

    @Test func aCountryYouAreNotInterestedInIsNeverSuggested() throws {
        let (container, repository) = try store()
        defer { withExtendedLifetime(container) {} }
        let lisbon = visit("lisbon", "PT", at: GeoPoint(longitude: -9.1, latitude: 38.7), days: 0)
        #expect(repository.pendingVisits(from: [lisbon], handled: []).count == 1)
        #expect(repository.pendingVisits(from: [lisbon], handled: [], ignoredCountries: ["PT"]).isEmpty)
    }

    @Test func tripsFarFromHomeMergeAndHomeVisitsBetweenDoNotJoinThem() throws {
        let (container, repository) = try store()
        defer { withExtendedLifetime(container) {} }
        let visits = [
            visit("home", "GB", at: london, days: 0, photos: 80),
            visit("edinburgh1", "GB", at: edinburgh, days: 3), visit("edinburgh2", "GB", at: edinburgh, days: 4),
            visit("home-again", "GB", at: london, days: 5, photos: 30),
        ]
        let home = HomeHistory([Home(countryCode: "GB")])
        let trips = repository.pendingVisits(from: visits, handled: [], home: home, homeBase: london)
        #expect(trips.count == 1)
        #expect(trips[0].memberIDs == ["edinburgh1", "edinburgh2"])
    }
}

@MainActor
struct AddCityTests {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private let lisbon = GeoPoint(longitude: -9.14, latitude: 38.72)

    private func tripToLisbon() -> VisitCluster {
        VisitCluster(
            id: "v", start: start, end: start.addingTimeInterval(3 * 86400), centre: lisbon, photoCount: 12, sampleIDs: ["v"],
            countryCode: "PT", countryName: "Portugal",
        )
    }

    @Test func aCityGoesIntoCitiesOnceWithAnEntryInTheTrip() throws {
        let container = try ArtifactsStore.makeContainer(.inMemory)
        defer { withExtendedLifetime(container) {} }
        let repository = Repository(context: container.mainContext)
        let cities = ExperienceCollection(name: "Cities", kind: .cities, ratingMode: .checklist)
        repository.context.insert(cities)
        let trip = Trip(name: "Portugal", start: start, end: start)
        repository.context.insert(trip)

        let first = try #require(try repository.addCity("Lisbon", for: tripToLisbon(), in: trip))
        #expect(first.item?.name == "Lisbon")
        #expect(first.item?.countryCode == "PT")
        #expect(first.item?.latitude == lisbon.latitude)
        #expect(first.trip === trip)

        // The same city again, on the same day, is the same entry; another day adds one.
        let again = try #require(try repository.addCity("Lisbon", for: tripToLisbon()))
        #expect(again === first)
        #expect((cities.items ?? []).count == 1)
    }

    @Test func noCitiesDrawerOrNoNameAddsNothing() throws {
        let container = try ArtifactsStore.makeContainer(.inMemory)
        defer { withExtendedLifetime(container) {} }
        let repository = Repository(context: container.mainContext)
        #expect(try repository.addCity("Lisbon", for: tripToLisbon()) == nil)
        let cities = ExperienceCollection(name: "Cities", kind: .cities, ratingMode: .checklist)
        repository.context.insert(cities)
        #expect(try repository.addCity("   ", for: tripToLisbon()) == nil)
    }
}
