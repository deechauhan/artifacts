import Foundation
import Geo
import Model
import Storage
import Testing
@testable import Features

struct MomentGrouperTests {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)
    private let cafe = GeoPoint(longitude: -0.1080, latitude: 51.5246)

    private func sighting(_ id: String, minutes: Double, at point: GeoPoint) -> PhotoSighting {
        PhotoSighting(id: id, date: origin.addingTimeInterval(minutes * 60), point: point)
    }

    @Test func photosCloseInTimeAndPlaceAreOneMoment() {
        let moments = MomentGrouper.moments(from: [
            sighting("b", minutes: 10, at: cafe),
            sighting("a", minutes: 0, at: cafe),
            sighting("c", minutes: 40, at: GeoPoint(longitude: -0.1085, latitude: 51.5248)),
        ])
        #expect(moments.count == 1)
        #expect(moments.first?.photoIDs == ["a", "b", "c"])
        #expect(moments.first?.id == "a")
    }

    @Test func aLongGapOrAWalkAcrossTownStartsANewMoment() {
        let moments = MomentGrouper.moments(from: [
            sighting("coffee", minutes: 0, at: cafe),
            sighting("lunch", minutes: 4 * 60, at: cafe),
            // Two kilometres away, ten minutes later.
            sighting("museum", minutes: 4 * 60 + 10, at: GeoPoint(longitude: -0.1270, latitude: 51.5194)),
        ])
        #expect(moments.map(\.id) == ["coffee", "lunch", "museum"])
    }

    @Test func samplesAreSpreadThroughTheMoment() {
        let moment = PhotoMoment(id: "1", start: origin, end: origin, centre: cafe, photoIDs: (1 ... 9).map(String.init))
        #expect(moment.samples(3) == ["1", "5", "9"])
        let small = PhotoMoment(id: "1", start: origin, end: origin, centre: cafe, photoIDs: ["1", "2"])
        #expect(small.samples(3) == ["1", "2"])
    }

    /// A single sample of a moment of several photos crashed the Labs screen on TestFlight (#284).
    @Test func anyNumberOfSamplesIsSafe() {
        let moment = PhotoMoment(id: "1", start: origin, end: origin, centre: cafe, photoIDs: (1 ... 5).map(String.init))
        #expect(moment.samples(1) == ["3"])
        #expect(moment.samples(0).isEmpty)
        #expect(moment.samples(-2).isEmpty)
        #expect(moment.samples(2) == ["1", "5"])
        #expect(moment.samples(9) == ["1", "2", "3", "4", "5"])
        let empty = PhotoMoment(id: "0", start: origin, end: origin, centre: cafe, photoIDs: [])
        #expect(empty.samples(1).isEmpty)
    }
}

struct MomentClassifierTests {
    @Test func aStreetPhotoIsNothingToKeep() {
        let evidence = MomentEvidence(labels: ["outdoor": 0.9, "street": 0.8, "building": 0.7])
        #expect(MomentClassifier.guess(evidence) == nil)
        #expect(!MomentClassifier.wantsPlaces(evidence))
    }

    @Test func faintLabelsDontCount() {
        let evidence = MomentEvidence(labels: ["coffee": 0.1, "food": 0.2])
        #expect(MomentClassifier.guess(evidence) == nil)
    }

    @Test func coffeeNearACafeIsThatCafe() throws {
        let evidence = MomentEvidence(
            labels: ["iced_coffee": 0.7, "cup": 0.6],
            places: [NearbyPlace(name: "Prufrock Coffee", kind: .cafe, metres: 25)],
        )
        #expect(MomentClassifier.wantsPlaces(evidence))
        let guess = try #require(MomentClassifier.guess(evidence))
        #expect(guess.kind == .cafes)
        #expect(guess.name == "Prufrock Coffee")
        #expect(guess.confidence > 0.8)
    }

    @Test func aCafeTooFarAwayIsntNamed() throws {
        let evidence = MomentEvidence(
            labels: ["coffee": 0.7],
            places: [NearbyPlace(name: "Down the road", kind: .cafe, metres: 400)],
        )
        let guess = try #require(MomentClassifier.guess(evidence))
        #expect(guess.kind == .cafes)
        #expect(guess.name == nil)
        #expect(guess.confidence < 0.5)
    }

    @Test func foodNearARestaurantIsThatRestaurant() throws {
        let evidence = MomentEvidence(
            labels: ["sushi": 0.8, "food": 0.9],
            places: [
                NearbyPlace(name: "Café next door", kind: .cafe, metres: 10),
                NearbyPlace(name: "Sushi Tetsu", kind: .restaurant, metres: 30),
            ],
        )
        let guess = try #require(MomentClassifier.guess(evidence))
        #expect(guess.kind == .restaurants)
        #expect(guess.name == "Sushi Tetsu")
    }

    @Test func aBoardingPassNamesTheAirline() throws {
        let lines = ["BOARDING PASS", "LONDON LHR TO TOKYO HND", "FLIGHT BA 0007", "GATE B32 SEAT 14A"]
        let flight = try #require(MomentClassifier.boardingPass(lines))
        #expect(flight.number == "BA 0007")
        #expect(flight.airline != nil)
        let guess = try #require(MomentClassifier.guess(MomentEvidence(text: lines)))
        #expect(guess.kind == .airlines)
    }

    @Test func aReceiptWithNumbersIsntABoardingPass() {
        #expect(MomentClassifier.boardingPass(["TABLE 12", "FLAT WHITE 3.40", "TOTAL 6.80"]) == nil)
    }

    @Test func aCinemaTicketIsAFilm() throws {
        let lines = ["ODEON LEICESTER SQUARE", "SCREEN 3", "ROW F SEAT 12"]
        #expect(MomentClassifier.isCinemaTicket(lines))
        let guess = try #require(MomentClassifier.guess(MomentEvidence(text: lines)))
        #expect(guess.kind == .films)
    }

    @Test func aPlaneAtAnAirportIsAFlightWithNoAirline() throws {
        let evidence = MomentEvidence(
            labels: ["airplane": 0.8],
            places: [NearbyPlace(name: "Heathrow", kind: .airport, metres: 60)],
        )
        let guess = try #require(MomentClassifier.guess(evidence))
        #expect(guess.kind == .airlines)
        #expect(guess.name == nil)
    }

    @Test func aPlaneSeenFromTheParkIsNothing() {
        #expect(MomentClassifier.guess(MomentEvidence(labels: ["airplane": 0.8, "sky": 0.9])) == nil)
    }
}

struct ModelJudgeTests {
    private let evidence = MomentEvidence(
        labels: ["latte": 0.8, "street": 0.2],
        text: ["PRUFROCK", "FLAT WHITE 3.40"],
        places: [NearbyPlace(name: "Prufrock Coffee", kind: .cafe, metres: 20)],
    )

    @Test func aNameFromTheEvidenceIsKept() {
        #expect(ModelJudge.grounded("prufrock coffee", in: evidence) == "Prufrock Coffee")
        #expect(ModelJudge.grounded("Prufrock", in: evidence) == "Prufrock")
    }

    @Test func aMadeUpNameIsDropped() throws {
        #expect(ModelJudge.grounded("Blue Bottle", in: evidence) == nil)
        // Capitals off a ticket read as a name would (#299).
        #expect(ModelJudge.readable("OPPENHEIMER") == "Oppenheimer")
        #expect(ModelJudge.readable("PERFECT DAYS") == "Perfect Days")
        #expect(ModelJudge.readable("McDonald's") == "McDonald's")
        #expect(ModelJudge.readable("2046") == "2046")
        let verdict = ModelJudge.Verdict(keepsake: .cafe, name: "Blue Bottle", others: [], reason: "A latte")
        let guess = try #require(ModelJudge.guess(from: verdict, evidence: evidence))
        #expect(guess.kind == .cafes)
        #expect(guess.name == nil)
        #expect(guess.reasons.contains { $0.contains("dropped") })
    }

    /// The other places it weighed (#336) are offered only if they're really nearby.
    @Test func theOthersItWeighedAreOfferedIfTheyreNearby() throws {
        let upstairs = MomentEvidence(
            labels: ["pizza": 0.8],
            places: [
                NearbyPlace(name: "McDonald's", kind: .restaurant, metres: 10),
                NearbyPlace(name: "Franco Manca", kind: .restaurant, metres: 15),
            ],
        )
        let verdict = ModelJudge.Verdict(
            keepsake: .restaurant, name: "Franco Manca", others: ["McDonald's", "Made Up Bistro"], reason: "Pizza in the photos",
        )
        let guess = try #require(ModelJudge.guess(from: verdict, evidence: upstairs))
        #expect(guess.name == "Franco Manca")
        #expect(guess.alternatives == ["McDonald's"])
        // The cross-check is in what the model is told.
        #expect(ModelJudge.instructions.contains("pizza is never McDonald's"))
    }

    @Test func nothingIsNoGuess() {
        let verdict = ModelJudge.Verdict(keepsake: .nothing, name: "", others: [], reason: "A street")
        #expect(ModelJudge.guess(from: verdict, evidence: evidence) == nil)
    }

    @Test func thePromptCarriesOnlyTheStrongLabelsTheTextAndThePlaces() {
        let prompt = ModelJudge.prompt(evidence, at: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(prompt.contains("latte (80%)"))
        #expect(!prompt.contains("street"))
        #expect(prompt.contains("PRUFROCK | FLAT WHITE 3.40"))
        #expect(prompt.contains("Prufrock Coffee (cafe, 20 m)"))
    }
}

struct CombiningGuessesTests {
    private let rules = MomentGuess(kind: .airlines, name: "British Airways", confidence: 0.9, reasons: ["Boarding pass"])

    @Test func theModelAgreeingWithoutANameKeepsTheRulesName() {
        let model = MomentGuess(kind: .airlines, name: nil, confidence: 0.5, reasons: ["A flight"])
        let combined = MomentGuess.combining(model: model, rules: rules)
        #expect(combined?.name == "British Airways")
        #expect(combined?.confidence == 0.9)
    }

    @Test func theModelSayingNothingOverrulesTheRules() {
        #expect(MomentGuess.combining(model: nil, rules: rules) == nil)
    }

    @Test func theModelChoosingAnotherKindWins() {
        let model = MomentGuess(kind: .cafes, name: "Pret", confidence: 0.8, reasons: ["Coffee"])
        #expect(MomentGuess.combining(model: model, rules: rules) == model)
    }
}

struct MemoriesQueueTests {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)
    private let point = GeoPoint(longitude: -0.1, latitude: 51.5)

    private func trip(_ id: String, daysAgo: Double) -> VisitCluster {
        let start = origin.addingTimeInterval(-daysAgo * 86400)
        return VisitCluster(
            id: id,
            start: start,
            end: start,
            centre: point,
            photoCount: 4,
            sampleIDs: [],
            countryCode: "PT",
            countryName: "Portugal",
        )
    }

    private func moment(
        _ id: String,
        daysAgo: Double,
        guess: MomentGuess?,
        status: InsightFinding.Status = .suggested,
    ) -> InsightFinding {
        let start = origin.addingTimeInterval(-daysAgo * 86400)
        let moment = PhotoMoment(id: id, start: start, end: start, centre: point, photoIDs: [id])
        var finding = InsightFinding(moment: moment, evidence: MomentEvidence(), rules: guess, model: nil, modelAsked: false)
        finding.status = status
        return finding
    }

    private let cafe = MomentGuess(kind: .cafes, name: "Prufrock Coffee", confidence: 0.85, reasons: ["Coffee"])

    @Test func tripsAndMomentsComeNewestFirst() {
        let queue = MemoriesQueue.make(
            trips: [trip("lisbon", daysAgo: 20)],
            moments: [moment("coffee", daysAgo: 2, guess: cafe), moment("old", daysAgo: 40, guess: cafe)],
        )
        #expect(queue.map(\.id) == ["moment:coffee", "trip:lisbon", "moment:old"])
    }

    @Test func sharedMomentsComeFirstTheLatestShareFirst() {
        let queue = MemoriesQueue.make(
            trips: [trip("lisbon", daysAgo: 1)],
            moments: [
                moment("coffee", daysAgo: 2, guess: cafe),
                moment("old share", daysAgo: 400, guess: cafe),
                moment("new share", daysAgo: 300, guess: cafe),
            ],
            first: ["old share", "new share"],
        )
        #expect(queue.map(\.id) == ["moment:new share", "moment:old share", "trip:lisbon", "moment:coffee"])
    }

    @Test func handledMomentsAndOnesWithNoGuessAreLeftOut() {
        let queue = MemoriesQueue.make(
            trips: [],
            moments: [
                moment("kept", daysAgo: 1, guess: cafe, status: .added),
                moment("turned down", daysAgo: 2, guess: cafe, status: .dismissed),
                moment("nothing", daysAgo: 1, guess: nil),
                moment("new", daysAgo: 3, guess: cafe),
            ],
        )
        #expect(queue.map(\.id) == ["moment:new"])
    }

    @Test func aMemoryIsWordedForWhatItIs() {
        #expect(MemoryText.title(.moment(moment("c", daysAgo: 1, guess: cafe))) == "A café: Prufrock Coffee")
        let unnamed = MomentGuess(kind: .films, name: nil, confidence: 0.7, reasons: ["A cinema ticket"])
        #expect(MemoryText.title(.moment(moment("f", daysAgo: 1, guess: unnamed))) == "A film?")
        #expect(MemoryText.title(.trip(trip("t", daysAgo: 5))) == "A trip to 🇵🇹 Portugal")
        #expect(MemoryText.title(.trip(trip("t", daysAgo: 5)), isRepeat: true) == "Another trip to 🇵🇹 Portugal")
        #expect(MemoryText.title(.trip(trip("t", daysAgo: 5)), city: "Lisbon") == "A trip to Lisbon, 🇵🇹 Portugal")
        #expect(MemoryText.title(.trip(trip("t", daysAgo: 5)), city: "Portugal") == "A trip to 🇵🇹 Portugal")
    }

    /// Labs can look through the whole library, not just the last year.
    @MainActor
    @Test func labsLooksBackAsFarAsAsked() throws {
        let insight = PhotoInsight()
        insight.days = 30
        let since = try #require(insight.since)
        #expect(abs(since.timeIntervalSinceNow + 30 * 86400) < 3600 * 2)
        insight.days = PhotoInsight.everything
        #expect(insight.since == nil)
    }
}

/// What the scan says it's doing (#337).
struct ScanActivityTests {
    @Test func eachStepSaysWhatItsDoing() {
        #expect(ScanActivity.reading(photo: 2, total: 3).words == "Reading photo 2 of 3")
        #expect(ScanActivity.downloading(photo: 1, total: 3).words == "Downloading photo 1 of 3 from iCloud")
        #expect(ScanActivity.askingMaps.words == "Asking Apple Maps what was nearby")
        #expect(ScanActivity.askingModel.words == "Checking with Apple Intelligence")
    }
}
