import Foundation
import Geo
import Testing
@testable import Storage

/// Camera photos without a place (#332): placed from a phone photo near them in time, or grouped
/// to ask about.
struct PlaceInferenceTests {
    private let day = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let sanFrancisco = GeoPoint(longitude: -122.42, latitude: 37.77)

    private func at(_ hours: Double) -> Date {
        day.addingTimeInterval(hours * 3600)
    }

    @Test func aCameraPhotoTakesThePlaceOfAPhonePhotoNearIt() {
        let phone = [PhotoSighting(id: "phone", date: at(10), point: sanFrancisco)]
        let camera = [UnplacedPhoto(id: "near", date: at(12)), UnplacedPhoto(id: "far", date: at(20))]
        let result = PlaceInference.infer(placed: phone, unplaced: camera)
        #expect(result.sightings.map(\.id) == ["near"])
        #expect(result.sightings.first?.point == sanFrancisco)
        #expect(result.left.map(\.id) == ["far"])
    }

    @Test func theNearestPhonePhotoWinsBeforeOrAfter() {
        let lisbon = GeoPoint(longitude: -9.14, latitude: 38.72)
        let phone = [
            PhotoSighting(id: "morning", date: at(8), point: lisbon),
            PhotoSighting(id: "evening", date: at(11), point: sanFrancisco),
        ]
        let result = PlaceInference.infer(placed: phone, unplaced: [UnplacedPhoto(id: "camera", date: at(10.5))])
        #expect(result.sightings.first?.point == sanFrancisco)
    }

    @Test func whatsLeftIsGroupedIntoSpansWorthAskingAbout() {
        let trip = (0 ..< 12).map { UnplacedPhoto(id: "trip\($0)", date: at(Double($0) * 6)) }
        let stray = [UnplacedPhoto(id: "stray", date: at(24 * 30))]
        let before = PhotoSighting(id: "before", date: at(-48), point: sanFrancisco)
        let spans = PlaceInference.spans(trip + stray, placed: [before])
        #expect(spans.count == 1)
        #expect(spans.first?.count == 12)
        #expect(spans.first?.id == "trip0")
        #expect(spans.first?.sampleIDs.count == VisitClusterer.sampleCount)
        #expect(spans.first?.before?.id == "before")
        #expect(spans.first?.after == nil)
    }
}
