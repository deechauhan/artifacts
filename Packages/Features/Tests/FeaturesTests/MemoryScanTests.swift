import Foundation
import Geo
import Model
import Storage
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

    /// A scan saved before #306 skipped photos kept in iCloud but marked them looked at. It loads,
    /// keeps every decision, and looks again at everything else.
    @Test func aScanFromBeforeICloudPhotosLooksAgainButKeepsDecisions() throws {
        let store = store()
        var old = ScanState()
        old.processed = ["kept", "dismissed", "skipped", "empty"]
        old.findings = [finding("kept", daysAgo: 1, status: .added), finding("dismissed", daysAgo: 2, status: .dismissed)]
        old.offPhone = 1
        old.nothing = 1
        old.total = 4
        old.startedAt = origin
        old.finishedAt = origin
        // As an older build wrote it: none of the fields added since.
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        for key in ["unreadable", "fromICloud", "version"] {
            json[key] = nil
        }
        try JSONSerialization.data(withJSONObject: json).write(to: store.url)

        let loaded = store.load()
        #expect(loaded.processed == ["kept", "dismissed"])
        #expect(loaded.findings.map(\.status) == [.added, .dismissed])
        #expect(loaded.finishedAt == nil)
        #expect(loaded.version == ScanState.currentVersion)
        // It carries on rather than staying finished, and the upgrade happens once.
        #expect(MemoryScanner(store: store).phase == .paused)
        #expect(store.load() == loaded)
    }

    @Test func aNewScanNeedsNoUpgrade() {
        var state = ScanState()
        state.processed = ["a"]
        #expect(state.upgrade() == false)
        #expect(state.processed == ["a"])
    }

    /// Home ground (#315): the country you lived in is never stamped from photos, and your home
    /// city isn't added; a city far away in the same country still is.
    @Test func homeGroundIsTheHomeCountryNearTheHomeBase() {
        var history = HomeHistory()
        history.setOnly(Home(countryCode: "GB"))
        let london = GeoPoint(longitude: -0.12, latitude: 51.5)
        let home = MemoryPlaces.HomeGround(history: history, base: london)
        let soho = GeoPoint(longitude: -0.13, latitude: 51.51)
        let edinburgh = GeoPoint(longitude: -3.19, latitude: 55.95)
        let paris = GeoPoint(longitude: 2.35, latitude: 48.85)
        #expect(home.isHomeCountry("GB", on: origin))
        #expect(!home.isHomeCountry("FR", on: origin))
        #expect(home.isHome(soho, code: "GB", on: origin))
        #expect(!home.isHome(edinburgh, code: "GB", on: origin))
        #expect(!home.isHome(paris, code: "FR", on: origin))
        // Before the home base is known, anywhere in the home country is home.
        #expect(MemoryPlaces.HomeGround(history: history).isHome(edinburgh, code: "GB", on: origin))
        // No home set: nowhere is.
        #expect(!MemoryPlaces.HomeGround().isHome(soho, code: "GB", on: origin))
    }

    /// Where photos without a place were (#332): your photos either side in one country say so.
    @Test func photosEitherSideInOneCountryAreAGoodGuess() throws {
        let catalog = CountryCatalog.shared
        let usa = try #require(catalog.country(code: "US"))
        let japan = try #require(catalog.country(code: "JP"))
        let both = PlaceGuesser.neighbourGuess(before: usa, after: usa)
        #expect(both?.countryCode == "US")
        #expect(both?.isGrounded == true)
        // Only one side: a hunch.
        #expect(PlaceGuesser.neighbourGuess(before: usa, after: nil)?.isGrounded == false)
        // The model's names: the usual other names, never a near miss, nothing for nothing.
        #expect(PlaceGuesser.country(named: "USA")?.code == "US")
        #expect(PlaceGuesser.country(named: "United States of America")?.code == "US")
        #expect(PlaceGuesser.country(named: "the United Kingdom")?.code == "GB")
        #expect(PlaceGuesser.country(named: "Portugal")?.code == "PT")
        #expect(PlaceGuesser.country(named: "") == nil)
        #expect(PlaceGuesser.country(named: "Atlantis") == nil)
        // A sign that names a country or a US state settles it.
        #expect(PlaceGuesser.textGuess(["WELCOME TO", "CALIFORNIA"])?.countryCode == "US")
        #expect(PlaceGuesser.textGuess(["Bienvenue en France"])?.countryCode == "FR")
        #expect(PlaceGuesser.textGuess(["SANTA MONICA", "PIER"]) == nil)
        #expect(PlaceGuesser.country(named: "California")?.code == "US")
        // Different countries either side: no guess from them alone.
        #expect(PlaceGuesser.neighbourGuess(before: usa, after: japan) == nil)
    }
}
