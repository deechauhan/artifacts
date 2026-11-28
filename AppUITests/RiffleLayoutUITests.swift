import XCTest

/// The riffle's front card sits inside the screen's margins, and a drawer of one is centred with
/// no jump rail (#263).
final class RiffleLayoutUITests: UITestCase {
    @MainActor
    func testTheFrontCardSitsInsideTheMargins() {
        let app = launch(["-resetState", "-sampleData"])
        openCollectionsAndWait(app)
        openDrawer(app, "Cafés")
        let card = labelled("Receipt, Prufrock Coffee", in: app, prefix: true)
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let screen = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(card.frame.minX, screen.minX + 16, "The card spills off the left: \(card.frame)")
        XCTAssertLessThanOrEqual(card.frame.maxX, screen.maxX - 16, "The card spills off the right: \(card.frame)")
        XCTAssertTrue(app.descendants(matching: .any)["riffleRail"].exists)
    }

    @MainActor
    func testADrawerOfOneIsCentredWithNoRail() {
        let app = launch(["-resetState"])
        draw("Savour a café", in: app)
        addNew("Caffè Nero", in: app)
        seal(app, drawer: "Cafés")
        openCollectionsAndWait(app)
        openDrawer(app, "Cafés")

        let card = labelled("Receipt, Caffè Nero", in: app, prefix: true)
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let screen = app.windows.firstMatch.frame
        XCTAssertEqual(card.frame.midX, screen.midX, accuracy: 2, "A lone card should be centred: \(card.frame)")
        XCTAssertFalse(app.descendants(matching: .any)["riffleRail"].exists, "One card has nowhere to jump")
        attachScreenshot(of: app, named: "riffle-of-one")
    }
}
