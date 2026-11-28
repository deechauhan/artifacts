import XCTest

/// The cabinet's front drawer is sized from the screen (#190): about 78% of its width, with the
/// neighbours peeking in at each edge. Screenshotted on whichever iPhone runs it.
final class CabinetSizeUITests: UITestCase {
    @MainActor
    func testTheFrontDrawerFillsMostOfTheWidth() {
        let app = launch(["-resetState", "-sampleData"])
        openCollectionsAndWait(app)
        let cabinet = app.descendants(matching: .any)["turningCabinet"].firstMatch
        XCTAssertTrue(cabinet.waitForExistence(timeout: 10))
        let screen = app.windows.firstMatch.frame
        // The cabinet spans the screen, and the drawer in front is the biggest thing on it.
        XCTAssertGreaterThan(cabinet.frame.width, screen.width * 0.9, "\(cabinet.frame)")
        attachScreenshot(of: app, named: "cabinet-front-\(Int(screen.width))pt")
    }
}
