import Foundation
import Geo
import Model
import SwiftData
import Testing
@testable import Storage

@MainActor
struct VisitSuggestionsTests {
    let container: ModelContainer
    let repository: Repository
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }

    init() throws {
        container = try ArtifactsStore.makeContainer(.inMemory)
        repository = Repository(context: container.mainContext)
        try BuiltInCollections.seedIfNeeded(in: repository.context)
    }

    private func date(_ month: Int, _ day: Int) -> Date {
        utc.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12)) ?? .now
    }

    private func visit(
        _ id: String,
        country: String? = "PT",
        from start: Date,
        to end: Date,
    ) -> VisitCluster {
        let name = country.flatMap { CountryCatalog.shared.country(code: $0)?.name }
        return VisitCluster(
            id: id,
            start: start,
            end: end,
            centre: GeoPoint(longitude: -9.14, latitude: 38.72),
            photoCount: 20,
            sampleIDs: ["a", "b"],
            countryCode: country,
            countryName: name,
        )
    }

    private func defaults() throws -> UserDefaults {
        let name = "visit-tests-\(UUID().uuidString)"
        return try #require(UserDefaults(suiteName: name))
    }

    @Test func acceptingAVisitStampsTheCountryAndMakesATrip() throws {
        let lisbon = visit("v1", from: date(6, 1), to: date(6, 7))
        let entry = try #require(try repository.acceptVisit(lisbon, calendar: utc))
        #expect(entry.item?.name == "Portugal")
        #expect(entry.item?.collection?.kind == .countries)
        #expect(entry.item?.countryCode == "PT")
        #expect(entry.date == lisbon.start)
        let trip = try #require(entry.trip)
        #expect(trip.name == "Portugal")
        #expect(trip.start == lisbon.start)
        #expect(trip.end == lisbon.end)
    }

    @Test func aSecondVisitToTheSameCountryAddsAnotherEntryAndTripNotAnotherStamp() throws {
        try repository.acceptVisit(visit("v1", from: date(6, 1), to: date(6, 7)), calendar: utc)
        try repository.acceptVisit(visit("v2", from: date(9, 10), to: date(9, 14)), calendar: utc)
        let countries = try #require(try repository.collections(includeHidden: true).first { $0.kind == .countries })
        let portugal = (countries.items ?? []).filter { $0.countryCode == "PT" }
        #expect(portugal.count == 1)
        #expect(portugal.first?.entries?.count == 2)
        #expect(try repository.trips().count == 2)
    }

    @Test func aVisitWithNoCountryAddsNothing() throws {
        let sea = visit("v1", country: nil, from: date(6, 1), to: date(6, 2))
        #expect(try repository.acceptVisit(sea, calendar: utc) == nil)
        #expect(try repository.trips().isEmpty)
    }

    @Test func handledVisitsAndVisitsAtSeaAreNotSuggested() {
        let one = visit("v1", from: date(6, 1), to: date(6, 7))
        let two = visit("v2", from: date(8, 1), to: date(8, 3))
        let sea = visit("v3", country: nil, from: date(9, 1), to: date(9, 3))
        let pending = repository.pendingVisits(from: [one, two, sea], handled: ["v1"], calendar: utc)
        #expect(pending.map(\.id) == ["v2"])
    }

    @Test func aVisitAlreadyInTheKeepsakesIsNotSuggestedAgain() throws {
        // Portugal already has an entry on the day the visit ended.
        try repository.acceptVisit(visit("old", from: date(6, 7), to: date(6, 7)), calendar: utc)
        let overlapping = visit("v1", from: date(6, 5), to: date(6, 8))
        let elsewhere = visit("v2", from: date(7, 20), to: date(7, 22))
        let pending = repository.pendingVisits(from: [overlapping, elsewhere], handled: [], calendar: utc)
        #expect(pending.map(\.id) == ["v2"])
    }

    @Test func decisionsAreRememberedAndCanBeForgotten() throws {
        let store = try defaults()
        let decisions = VisitDecisions(defaults: store)
        #expect(decisions.handled.isEmpty)
        decisions.markHandled("b")
        decisions.markHandled("a")
        decisions.markHandled("a")
        #expect(decisions.handled == ["a", "b"])
        decisions.reset()
        #expect(decisions.handled.isEmpty)
    }

    // MARK: - Why a visit is or isn't offered (#309)

    @Test func eachVisitSaysWhyItIsOrIsntOffered() throws {
        var home = HomeHistory()
        home.setOnly(Home(countryCode: "GB"))
        let jersey = visit("jersey", country: "JE", from: date(7, 1), to: date(7, 3))
        let atSea = visit("sea", country: nil, from: date(7, 5), to: date(7, 5))
        let london = visit("london", country: "GB", from: date(7, 8), to: date(7, 8))
        let america = visit("us", country: "US", from: date(8, 1), to: date(8, 9))
        let turnedDown = visit("down", country: "ES", from: date(9, 1), to: date(9, 3))
        #expect(repository.standing(of: jersey, handled: [], home: home, calendar: utc) == .waiting)
        #expect(repository.standing(of: atSea, handled: [], home: home, calendar: utc) == .atSea)
        #expect(repository.standing(of: london, handled: [], home: home, calendar: utc) == .atHome)
        let ignored: Set = ["US"]
        let unwanted = repository.standing(of: america, handled: [], home: home, ignoredCountries: ignored, calendar: utc)
        #expect(unwanted == .notInterested)
        #expect(repository.standing(of: turnedDown, handled: ["down"], home: home, calendar: utc) == .dealtWith)
        // Kept: the country has an entry on those days, whatever else is true.
        _ = try repository.acceptVisit(america, calendar: utc)
        let kept = repository.standing(of: america, handled: ["us"], home: home, ignoredCountries: ignored, calendar: utc)
        #expect(kept == .alreadyKept)
        // And only the waiting ones are offered.
        let offered = repository.pendingVisits(
            from: [jersey, atSea, london, america, turnedDown],
            handled: ["down"],
            home: home,
            calendar: utc,
        )
        #expect(offered.map(\.id) == ["jersey"])
    }

    @Test func aFilmWatchedSomewhereStampsThatCountry() throws {
        let tokyo = GeoPoint(longitude: 139.70, latitude: 35.66)
        let stamp = try #require(repository.stampCountry(at: tokyo, on: date(5, 1)))
        #expect(stamp.name == "Japan")
        #expect(stamp.entries?.count == 1)
        // Once a day, however many films.
        repository.stampCountry(at: tokyo, on: date(5, 1))
        #expect(stamp.entries?.count == 1)
        #expect(repository.stampCountry(at: GeoPoint(longitude: -30, latitude: 30), on: date(5, 1)) == nil)
    }

    @Test func aCityCanBeAddedAtAPoint() throws {
        let entry = try #require(try repository.addCity(
            "Barcelona",
            at: GeoPoint(longitude: 2.17, latitude: 41.39),
            countryCode: "ES",
            on: date(4, 2),
        ))
        #expect(entry.item?.name == "Barcelona")
        #expect(entry.item?.collection?.kind == .cities)
        #expect(entry.item?.latitude == 41.39)
        // Its country is stamped too, as for any place logged.
        let spain = try repository.collections(includeHidden: true).first { $0.kind == .countries }?.items?
            .first { $0.countryCode == "ES" }
        #expect(spain != nil)
    }

    /// A road trip (#309): a photo at each stop, a hundred miles apart, every day for a week. The
    /// scan's visits are one photo each; together they're one trip.
    @Test func aRoadTripWithAPhotoAtEachStopIsOneTrip() {
        let stops = (0 ..< 7).map { day in
            PhotoSighting(
                id: "stop\(day)",
                date: date(8, 1 + day),
                point: GeoPoint(longitude: -118.24 + Double(day) * 1.8, latitude: 34.05 + Double(day) * 0.3),
            )
        }
        let strays = [
            PhotoSighting(id: "lisbon", date: date(9, 1), point: GeoPoint(longitude: -9.14, latitude: 38.72)),
            PhotoSighting(id: "porto", date: date(9, 2), point: GeoPoint(longitude: -8.61, latitude: 41.15)),
        ]
        // The old rule (three photos within 40 km) found nothing at all.
        #expect(VisitClusterer.clusters(from: stops + strays).isEmpty)
        let visits = VisitClusterer.clusters(from: stops + strays, minimumPhotos: 1)
        #expect(visits.count == 9)
        let offered = repository.pendingVisits(from: visits, handled: [], calendar: utc)
        // One trip to the United States; two photos in Portugal aren't a trip.
        #expect(offered.map(\.countryCode) == ["US"])
        #expect(offered.first?.photoCount == 7)
        #expect(offered.first?.memberIDs.count == 7)
        // Turning down part of it leaves the rest; turning down all of it deals with it.
        #expect(repository.pendingVisits(from: visits, handled: ["stop0"], calendar: utc).first?.photoCount == 6)
        let all = Set(stops.map(\.id))
        let trips = repository.trips(from: visits, handled: all, calendar: utc)
        #expect(trips.map(\.standing) == [.dealtWith])
    }

    /// A city in the country you live in doesn't stamp it (#315), and its trip has no stamp.
    @Test func aCityAtHomeDoesntStampTheCountry() throws {
        let edinburgh = GeoPoint(longitude: -3.19, latitude: 55.95)
        let entry = try #require(try repository.addCity(
            "Edinburgh",
            at: edinburgh,
            countryCode: "GB",
            on: date(3, 1),
            stampsCountry: false,
        ))
        #expect(entry.item?.name == "Edinburgh")
        let countries = try repository.collections(includeHidden: true).first { $0.kind == .countries }
        #expect(countries?.items?.contains { $0.countryCode == "GB" } != true)
        let trip = repository.tripWithoutStamp(
            for: visit("ed", country: "GB", from: date(3, 1), to: date(3, 3)),
            named: "Edinburgh",
        )
        #expect(trip.name == "Edinburgh")
        #expect(trip.end == date(3, 3))
    }
}
