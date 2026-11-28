import Foundation
import Geo
import Model
import SwiftData
import Testing
@testable import Storage

struct HomeHistoryTests {
    private let calendar = Calendar(identifier: .gregorian)

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    @Test func noHomeMeansNothingIsHome() {
        #expect(!HomeHistory().isHome(countryCode: "GB", on: day(2026, 1, 1)))
        #expect(HomeHistory().current == nil)
    }

    @Test func theFirstHomeCountsFromAlways() {
        var history = HomeHistory()
        history.setOnly(Home(countryCode: "gb"))
        #expect(history.isHome(countryCode: "GB", on: day(1990, 1, 1)))
        #expect(history.current?.countryCode == "GB")
        #expect(!history.isHome(countryCode: "PT", on: day(2026, 1, 1)))
    }

    @Test func movingKeepsTheOldHomeForOldPhotos() {
        var history = HomeHistory([Home(countryCode: "GB")])
        history.moved(to: Home(countryCode: "DE", city: "Berlin", since: day(2025, 3, 1)))
        // Before the move, the UK was home and Germany a trip; after it, the other way round.
        #expect(history.isHome(countryCode: "GB", on: day(2024, 12, 1)))
        #expect(!history.isHome(countryCode: "DE", on: day(2024, 12, 1)))
        #expect(history.isHome(countryCode: "DE", on: day(2025, 6, 1)))
        #expect(!history.isHome(countryCode: "GB", on: day(2025, 6, 1)))
        #expect(history.current?.city == "Berlin")
    }

    @Test func aMoveReplacesMovesFromTheSameDateOn() {
        var history = HomeHistory([Home(countryCode: "GB")])
        history.moved(to: Home(countryCode: "DE", since: day(2025, 3, 1)))
        history.moved(to: Home(countryCode: "NL", since: day(2025, 1, 1)))
        #expect(history.homes.map(\.countryCode) == ["GB", "NL"])
    }

    @Test func itIsKeptInSettings() throws {
        let defaults = try #require(UserDefaults(suiteName: "HomeHistoryTests"))
        defaults.removePersistentDomain(forName: "HomeHistoryTests")
        let store = HomeStore(defaults: defaults)
        store.history = HomeHistory([Home(countryCode: "GB"), Home(countryCode: "DE", since: day(2025, 3, 1))])
        #expect(HomeStore(defaults: defaults).history.homes.count == 2)
        store.reset()
        #expect(HomeStore(defaults: defaults).history.current == nil)
    }

    @Test func theLikelyHomeIsWhereMostDaysWerePhotographed() {
        let point = GeoPoint(longitude: 0, latitude: 51)
        func visit(_ code: String, _ start: Date, days: Int) -> VisitCluster {
            VisitCluster(
                id: "\(code)\(start)", start: start, end: start.addingTimeInterval(Double(days - 1) * 86400),
                centre: point, photoCount: 5, sampleIDs: [], countryCode: code, countryName: code,
            )
        }
        let visits = [
            visit("GB", day(2026, 1, 1), days: 20), visit("PT", day(2026, 2, 1), days: 7),
            visit("GB", day(2026, 3, 1), days: 30),
        ]
        #expect(HomeHistory.likelyHome(from: visits, calendar: calendar) == "GB")
        #expect(HomeHistory.likelyHome(from: [], calendar: calendar) == nil)
    }
}

@MainActor
struct HomeVisitSuggestionTests {
    @Test func visitsToHomeAreNeverSuggestedButTripsAbroadAre() throws {
        let container = try ArtifactsStore.makeContainer(.inMemory)
        let repository = Repository(context: container.mainContext)
        let point = GeoPoint(longitude: 0, latitude: 51)
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        func visit(_ code: String) -> VisitCluster {
            VisitCluster(
                id: code,
                start: start,
                end: start,
                centre: point,
                photoCount: 4,
                sampleIDs: [],
                countryCode: code,
                countryName: code,
            )
        }
        let visits = [visit("GB"), visit("PT")]
        #expect(repository.pendingVisits(from: visits, handled: []).map(\.id) == ["GB", "PT"])
        let home = HomeHistory([Home(countryCode: "GB")])
        #expect(repository.pendingVisits(from: visits, handled: [], home: home).map(\.id) == ["PT"])
    }
}
