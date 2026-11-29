import XCTest

/// Labs: find keepsakes in photos (#267). Opens from Settings → Photos and runs a scan of
/// everything, not just the last year; with photos on the simulator it lists what it found.
final class PhotoInsightUITests: UITestCase {
    @MainActor
    func testTheLabsScanRunsFromSettings() {
        let app = launch(["-resetState"])
        openPhotoMemoriesSettings(app)
        let link = app.buttons["photoInsightLink"]
        for _ in 0 ..< 4 where !link.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(link.waitForExistence(timeout: 10), "No Labs link in Settings → Photos")
        link.tap()
        XCTAssertTrue(app.navigationBars["Keepsakes in photos"].waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "photo-insight-start")

        // Look back through everything, however old.
        app.buttons["insightLookBack"].tap()
        let everything = app.buttons["Everything"]
        XCTAssertTrue(everything.waitForExistence(timeout: 5), "No way to look through everything")
        everything.tap()
        XCTAssertTrue(labelled("Every photo and video you have", in: app, prefix: true).waitForExistence(timeout: 5))

        // The first scan asks for the photo library: allow it if the system asks (the button's
        // wording varies by iOS version, so take any "Allow…" that isn't "Don't Allow").
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.buttons["insightRunButton"].tap()
        let allow = springboard.alerts.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] 'Allow' AND NOT (label CONTAINS[c] 'Don')"),
        ).firstMatch
        if allow.waitForExistence(timeout: 5) {
            allow.tap()
        }
        let summary = labelled("Moments looked at", in: app, prefix: true)
        let started = summary.waitForExistence(timeout: 60)
        attachScreenshot(of: app, named: "photo-insight-running")
        XCTAssertTrue(started, "The scan didn't start")
        // Done when the run button is back.
        XCTAssertTrue(app.buttons["insightRunButton"].waitForExistence(timeout: 300), "The scan didn't finish")
        attachScreenshot(of: app, named: "photo-insight-results")
        app.swipeUp()
        app.swipeUp()
        attachScreenshot(of: app, named: "photo-insight-findings")
    }
}
