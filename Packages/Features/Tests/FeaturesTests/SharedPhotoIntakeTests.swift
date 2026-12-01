import Foundation
import Geo
import Inbox
import Storage
import Testing
@testable import Features

/// Share → Artifacts (#300): what's shared is offered first in the memories when its moment is
/// recognised, and drafted for quick-log, with its photo, when it isn't.
@MainActor
struct SharedPhotoIntakeTests {
    private func inbox() -> SharedInbox {
        SharedInbox(folder: FileManager.default.temporaryDirectory.appendingPathComponent("shared-\(UUID().uuidString)"))
    }

    private func scanner() -> MemoryScanner {
        MemoryScanner(store: MemoryScanStore(url: FileManager.default.temporaryDirectory
                .appendingPathComponent("scan-\(UUID().uuidString).json")))
    }

    private func file(_ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-\(name)")
        try Data("not really a photo".utf8).write(to: url)
        return url
    }

    private func finding(_ id: String) -> InsightFinding {
        let moment = PhotoMoment(
            id: id,
            start: Date(timeIntervalSince1970: 1000),
            end: Date(timeIntervalSince1970: 2000),
            centre: GeoPoint(longitude: 0, latitude: 51),
            photoIDs: [id],
        )
        let guess = MomentGuess(kind: .cafes, name: "Monmouth", confidence: 0.9, reasons: ["Coffee"])
        return InsightFinding(moment: moment, evidence: MomentEvidence(), rules: guess, model: nil, modelAsked: false)
    }

    private func photo(taken: Date?) -> ProcessedPhoto {
        ProcessedPhoto(imageData: Data([1]), thumbnailData: Data([2]), takenAt: taken, latitude: nil, longitude: nil)
    }

    @Test func aRecognisedMomentIsOfferedFirstAndTheInboxEmpties() async throws {
        let inbox = inbox()
        let scanner = scanner()
        try inbox.add(file: file("a.jpg"), isVideo: false)
        let reader = SharedPhotoIntake.Reader(
            moment: { _ in finding("shared").moment },
            analyze: { _ in finding("shared") },
            keep: { _, _ in nil },
        )
        let outcome = await SharedPhotoIntake.take(from: inbox, scanner: scanner, reader: reader)
        #expect(outcome.offered == 1)
        #expect(outcome.draft == nil)
        #expect(scanner.shared == ["shared"])
        #expect(scanner.pending.map(\.id) == ["shared"])
        #expect(inbox.items().isEmpty)
    }

    @Test func whatCantBePlacedIsOneDraftWithItsPhotos() async throws {
        let inbox = inbox()
        let scanner = scanner()
        let early = Date(timeIntervalSince1970: 5000)
        try inbox.add(file: file("a.jpg"), isVideo: false, sharedAt: Date(timeIntervalSince1970: 1))
        try inbox.add(file: file("b.jpg"), isVideo: false, sharedAt: Date(timeIntervalSince1970: 2))
        var dates = [Date(timeIntervalSince1970: 9000), early]
        let reader = SharedPhotoIntake.Reader(
            moment: { _ in nil },
            analyze: { _ in nil },
            keep: { _, _ in photo(taken: dates.removeFirst()) },
        )
        let outcome = await SharedPhotoIntake.take(from: inbox, scanner: scanner, reader: reader)
        #expect(outcome.offered == 0)
        #expect(outcome.draft?.photos.count == 2)
        // The draft is dated when the earliest was taken.
        #expect(outcome.draft?.date == early)
        #expect(scanner.pending.isEmpty)
    }

    @Test func sharingAMemoryTurnedDownOffersItAgainButOneKeptStaysKept() {
        let scanner = scanner()
        scanner.offer(finding("one"))
        scanner.dismiss(finding("one"))
        #expect(scanner.pending.isEmpty)
        scanner.offer(finding("one"))
        #expect(scanner.pending.map(\.id) == ["one"])
        #expect(scanner.state.findings.count == 1)
    }
}
