import Foundation
import Model
import Testing
@testable import Features

// MARK: - Through time (#338)

struct TimelineStopsTests {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .now
    }

    @Test func byMonthEachStopIsAMonthsEnd() {
        let stops = TimelineStops.stops(from: date(2024, 5, 14), to: date(2024, 8, 3), step: .month, calendar: utc)
        // May, June, July, and August so far.
        #expect(stops.count == 4)
        #expect(utc.component(.month, from: stops[0]) == 5)
        #expect(utc.component(.day, from: stops[0]) == 31)
        #expect(stops.last == date(2024, 8, 3))
    }

    @Test func byYearThereAreFewer() {
        let stops = TimelineStops.stops(from: date(2023, 2, 1), to: date(2025, 6, 1), step: .year, calendar: utc)
        #expect(stops.count == 3)
    }

    @Test func aFilterUntilADateLeavesOutWhatCameAfter() {
        let earlier = Entry(date: date(2024, 1, 1))
        let later = Entry(date: date(2024, 9, 1))
        var filter = AtlasFilter()
        filter.until = date(2024, 6, 30)
        #expect(filter.isActive)
        #expect(filter.matches(earlier))
        #expect(!filter.matches(later))
    }
}
