import XCTest

/// The app's ink can be changed in Settings (curated, all readable), and the choice sticks.
final class InkUITests: UITestCase {
    @MainActor
    func testChoosingAnInkInSettings() {
        let app = launch(["-resetState", "-sampleData"])
        openSettings(app)
        let plum = app.buttons["ink-plum"]
        XCTAssertTrue(plum.waitForExistence(timeout: 10), "No ink to choose in Settings")
        XCTAssertTrue(plum.isSelected, "Plum isn't the default ink")
        let blue = app.buttons["ink-ink"]
        blue.tap()
        XCTAssertTrue(waitUntilSelected(blue, true), "Ink blue wasn't chosen")
        XCTAssertFalse(plum.isSelected)
        attachScreenshot(of: app, named: "settings-ink-blue")

        // It sticks: back out and in again.
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout: 10))
        openSettings(app)
        XCTAssertTrue(app.buttons["ink-ink"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["ink-ink"].isSelected, "The ink wasn't remembered")
    }
}
