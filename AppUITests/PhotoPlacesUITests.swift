import XCTest

/// Find places in my photos (#64): Settings leads to the screen that explains what it reads. The
/// system's photo permission and library can't be driven from here, so the scan itself is covered
/// by unit tests.
final class PhotoPlacesUITests: UITestCase {
    @MainActor
    func testSettingsLeadsToTheScreenThatExplainsWhatItReads() {
        let app = launch(["-resetState"])
        openPhotoMemoriesSettings(app)
        // It's under Advanced, at the foot of a lazy list: scroll down to it.
        let link = app.buttons["photoPlacesLink"]
        for _ in 0 ..< 6 where !link.waitForExistence(timeout: 1) {
            app.swipeUp()
        }
        XCTAssertTrue(link.waitForExistence(timeout: 10), "No way to find places in photos in Settings")
        link.tap()
        XCTAssertTrue(app.navigationBars["Photo places"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["findPlacesButton"].waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "photo-places")
    }
}
