import Foundation
import Geo
import Model
import Testing
@testable import Features

@MainActor
struct MemoryScanTests {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)

    private func store() -> MemoryScanStore {
        MemoryScanStore(url: FileManager.default.temporaryDirectory.appendingPathComponent("scan-\(UUID().uuidString).json"))
    }

    private func finding(_ id: String, daysAgo: Double, status: InsightFinding.Status = .suggested) -> InsightFinding {
        let start = origin.addingTimeInterval(-daysAgo * 86400)
        let moment = PhotoMoment(
            id: id,
            start: start,
            end: start,
            centre: GeoPoint(longitude: -0.1, latitude: 51.5),
            photoIDs: [id],
        )
        let guess = MomentGuess(kind: .cafes, name: "Prufrock Coffee", confidence: 0.85, reasons: ["Coffee"])
        var finding = InsightFinding(
            moment: moment,
            evidence: MomentEvidence(labels: ["latte": 0.8]),
            rules: guess,
            model: nil,
            modelAsked: false,
        )
        finding.status = status
        return finding
    }

    @Test func theStateSurvivesTheAppClosing() {
        let store = store()
        var state = ScanState()
        state.processed = ["a", "b", "c"]
        state.total = 10
        state.nothing = 2
        state.startedAt = origin
        state.findings = [finding("a", daysAgo: 1)]
        store.save(state)

        let scanner = MemoryScanner(store: store)
        #expect(scanner.state == state)
        // Started but not finished: it carries on, rather than starting again.
        #expect(scanner.phase == .paused)
        #expect(scanner.hasWork)
        #expect(scanner.state.progress == 0.3)
    }

    @Test func aFinishedScanStaysFinishedAndOnlyLooksAtNewPhotosLater() {
        let store = store()
        var state = ScanState()
        state.processed = ["a"]
        state.total = 1
        state.startedAt = origin
        state.finishedAt = origin
        store.save(state)
        let scanner = MemoryScanner(store: store)
        #expect(scanner.phase == .finished)
        #expect(!scanner.hasWork)
        #expect(scanner.state.processed == ["a"])
    }

    @Test func pendingIsNewestFirstWithoutWhatWasDealtWith() {
        var state = ScanState()
        state.findings = [
            finding("old", daysAgo: 30), finding("new", daysAgo: 2),
            finding("kept", daysAgo: 1, status: .added), finding("no", daysAgo: 3, status: .dismissed),
        ]
        #expect(state.pending.map(\.id) == ["new", "old"])
    }

    @Test func keepingAndDismissingAreRemembered() {
        let store = store()
        var state = ScanState()
        state.findings = [finding("a", daysAgo: 1), finding("b", daysAgo: 2)]
        store.save(state)

        let scanner = MemoryScanner(store: store)
        scanner.dismiss(state.findings[0])
        #expect(scanner.pending.map(\.id) == ["b"])
        // A fresh start of the app: still dealt with.
        #expect(MemoryScanner(store: store).pending.map(\.id) == ["b"])
    }

    @Test func startingOverForgetsEverything() {
        let store = store()
        var state = ScanState()
        state.processed = ["a"]
        state.startedAt = origin
        state.findings = [finding("a", daysAgo: 1)]
        store.save(state)

        let scanner = MemoryScanner(store: store)
        scanner.startOver()
        #expect(scanner.state == ScanState())
        #expect(scanner.phase == .idle)
        #expect(MemoryScanner(store: store).state == ScanState())
    }

    @Test func aMomentWithEverythingInItSurvivesTheRoundTrip() throws {
        let original = finding("a", daysAgo: 1)
        let data = try JSONEncoder().encode(original)
        #expect(try JSONDecoder().decode(InsightFinding.self, from: data) == original)
    }
}
