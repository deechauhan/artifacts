import CoreGraphics
import Foundation
import Geo
import MapKit
import Testing
@testable import Features

/// The flat map the globe unrolls into, framed as Apple's map shows it (#339).
struct AtlasFlatFrameTests {
    private let size = CGSize(width: 393, height: 852)

    @Test func mercatorHeightsRoundTrip() {
        for latitude in [-80.0, -45, -10, 0, 10, 35.5, 51.5, 70] {
            let height = AtlasFlatFrame.mercator(latitude)
            #expect(abs(AtlasFlatFrame.latitude(mercator: height) - latitude) < 1e-9)
        }
        #expect(abs(AtlasFlatFrame.mercator(0)) < 1e-12)
        // The map's edge is a height of 180 in these units.
        #expect(abs(AtlasFlatFrame.mercator(85.0511) - AtlasFlatFrame.edge) < 0.01)
    }

    @Test func theMiddleOfTheFrameIsItsCentre() {
        let frame = AtlasFlatFrame(centre: GeoPoint(longitude: 10, latitude: 30), span: 120, size: size)
        let middle = frame.point(GeoPoint(longitude: 10, latitude: 30))
        #expect(abs(middle.x - size.width / 2) < 1e-6)
        #expect(abs(middle.y - size.height / 2) < 1e-6)
        // East is right, north is up.
        #expect(frame.point(GeoPoint(longitude: 20, latitude: 30)).x > middle.x)
        #expect(frame.point(GeoPoint(longitude: 10, latitude: 40)).y < middle.y)
    }

    @Test func screenPointsMapBackToThePlace() {
        let frame = AtlasFlatFrame(centre: GeoPoint(longitude: -40, latitude: 20), span: 90, size: size)
        let lisbon = GeoPoint(longitude: -9.14, latitude: 38.72)
        let back = frame.geoPoint(at: frame.point(lisbon))
        #expect(abs(back.longitude - lisbon.longitude) < 1e-6)
        #expect(abs(back.latitude - lisbon.latitude) < 1e-6)
    }

    @Test func aFrameAndItsMapRectAgree() {
        let frame = AtlasFlatFrame(centre: GeoPoint(longitude: 139.7, latitude: 35.7), span: 60, size: size)
        let rect = frame.mapRect
        // The rect has the screen's shape, so the map shows exactly it.
        #expect(abs(rect.width / rect.height - Double(size.width / size.height)) < 1e-9)
        let again = AtlasFlatFrame(mapRect: rect, size: size)
        #expect(abs(again.span - frame.span) < 1e-6)
        #expect(abs(again.longitude - frame.longitude) < 1e-6)
        #expect(abs(again.middle - frame.middle) < 1e-6)
    }

    @Test func aFrameNeverRunsOffTheTopOfTheMap() {
        // Wide enough that the screen holds most of the world's height: the middle comes down.
        let frame = AtlasFlatFrame(centre: GeoPoint(longitude: 0, latitude: 70), span: 150, size: size)
        let half = Double(size.height) / 2 / frame.scale
        #expect(frame.middle + half <= AtlasFlatFrame.edge + 1e-9)
        #expect(frame.mapRect.minY >= -1e-3)
    }

    @Test func theUnrolledMapMatchesTheGlobesScaleAtItsMiddle() {
        let radius = AtlasGlobe.radius(fitting: size)
        let span = AtlasFlatFrame.span(width: size.width, globeRadius: radius)
        let frame = AtlasFlatFrame(centre: GeoPoint(longitude: 0, latitude: 0), span: span, size: size)
        // A degree at the middle is as wide flat as it was on the ball.
        #expect(abs(frame.scale - radius * .pi / 180) < 1e-9)
        // Twice the zoom, half the span.
        #expect(abs(AtlasFlatFrame.span(width: size.width, globeRadius: radius * 2) - span / 2) < 1e-9)
    }
}

/// The morph's timing: a pure function of the date, eased, from where a pinch left it.
struct AtlasMorphTests {
    @Test func anUnrollRunsFromWhereItStartsToFlat() {
        let start = Date(timeIntervalSince1970: 1000)
        let morph = AtlasMorph(direction: .unroll, from: 0.4, start: start, duration: 0.8)
        #expect(morph.progress(at: start.addingTimeInterval(-1)) == 0.4)
        #expect(morph.progress(at: start) == 0.4)
        #expect(morph.progress(at: start.addingTimeInterval(0.8)) == 1)
        #expect(morph.progress(at: start.addingTimeInterval(5)) == 1)
        let middle = morph.progress(at: start.addingTimeInterval(0.4))
        #expect(middle > 0.4 && middle < 1)
        #expect(!morph.isFinished(at: start.addingTimeInterval(0.79)))
        #expect(morph.isFinished(at: start.addingTimeInterval(0.8)))
    }

    @Test func aRollUpGoesBackToTheGlobe() {
        let start = Date(timeIntervalSince1970: 1000)
        let morph = AtlasMorph(direction: .rollUp, from: 1, start: start, duration: 0.8)
        #expect(morph.target == 0)
        #expect(morph.progress(at: start) == 1)
        #expect(morph.progress(at: start.addingTimeInterval(0.8)) == 0)
    }

    @MainActor
    @Test func theMapMovesFirstOnlyWhenItsAwayFromWhereItWillRollUp() {
        let rect = MKMapRect(x: 1000, y: 2000, width: 50000, height: 100_000)
        #expect(!AtlasStage.differs(rect, rect))
        #expect(!AtlasStage.differs(rect, rect.offsetBy(dx: 500, dy: 0)))
        #expect(AtlasStage.differs(rect, rect.offsetBy(dx: 10000, dy: 0)))
        #expect(AtlasStage.differs(rect, MKMapRect(x: 1000, y: 2000, width: 30000, height: 60000)))
    }
}

/// What each step of Through time brings (#338).
struct AtlasHistoryTests {
    private func stops(_ count: Int) -> [Date] {
        (0 ..< count).map { Date(timeIntervalSince1970: Double($0) * 86400 * 31) }
    }

    @Test func eachStepBringsWhatWasntThereBefore() {
        let paris = UUID()
        let tokyo = UUID()
        let history = AtlasHistory(
            stops: stops(3),
            visited: [["FR"], ["FR"], ["FR", "JP"]],
            places: [[paris], [paris], [paris, tokyo]],
            points: [paris: GeoPoint(longitude: 2.35, latitude: 48.86), tokyo: GeoPoint(longitude: 139.7, latitude: 35.7)],
        )
        #expect(history.news(at: 0) == AtlasNews(countries: ["FR"], places: [paris]))
        #expect(history.news(at: 1).isEmpty)
        #expect(history.news(at: 2) == AtlasNews(countries: ["JP"], places: [tokyo]))
        #expect(history.news(at: 7).isEmpty)
    }

    @Test func theGlobeTurnsToWhatsNew() throws {
        let tokyo = UUID()
        let history = AtlasHistory(
            stops: stops(1), visited: [[]], places: [[tokyo]],
            points: [tokyo: GeoPoint(longitude: 139.7, latitude: 35.7)],
        )
        let focus = try #require(history.focus(for: AtlasNews(countries: [], places: [tokyo])))
        #expect(abs(focus.longitude - 139.7) < 0.01)
        #expect(abs(focus.latitude - 35.7) < 0.01)
        #expect(history.focus(for: AtlasNews(countries: [], places: [])) == nil)
    }

    @Test func whatsNewIsSaidInWords() {
        #expect(AtlasNews(countries: [], places: []).words == nil)
        #expect(AtlasNews(countries: ["JP"], places: []).words == "1 new country")
        #expect(AtlasNews(countries: ["JP", "KR"], places: [UUID(), UUID(), UUID()]).words == "2 new countries · 3 places")
        #expect(AtlasNews(countries: [], places: [UUID()]).words == "1 place")
    }
}

/// A long ranked drawer's rail reads No. 1, then round numbers.
struct RankedMarksTests {
    @Test func shortDrawersLabelEveryRank() {
        #expect(RiffleIndex.rankedMarks(count: 4) == [1, 2, 3, 4])
        #expect(RiffleIndex.rankedMarks(count: 12) == Array(1 ... 12))
    }

    @Test func longerDrawersLabelRoundNumbers() {
        #expect(RiffleIndex.rankedMarks(count: 24) == [1, 5, 10, 15, 20])
        #expect(RiffleIndex.rankedMarks(count: 60) == [1, 10, 20, 30, 40, 50, 60])
        let thousand = RiffleIndex.rankedMarks(count: 1000)
        #expect(thousand.first == 1)
        #expect(thousand.count <= RiffleIndex.maximumMarks)
        #expect(thousand.dropFirst().allSatisfy { $0.isMultiple(of: 100) })
    }
}
