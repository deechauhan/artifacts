import XCTest

/// Memories from your photos, in the Journal (#279): where you live first, then the photos looked
/// through, then what's found, one at a time. Uses the photos on the simulator: a BA boarding
/// pass, an Odeon ticket and a street sign, all taken in London in the last month.
final class MemoriesUITests: UITestCase {
    @MainActor
    func testTheJournalAsksWhereYouLiveThenDealsMemories() {
        let app = launch(["-resetState", "-memories"])

        // Where you live: somewhere else than the suggestion, the United Kingdom.
        let elsewhere = app.buttons["homeSomewhereElse"]
        XCTAssertTrue(elsewhere.waitForExistence(timeout: 10), "The Journal didn't ask where you live")
        attachScreenshot(of: app, named: "memories-home")
        elsewhere.tap()
        let search = app.searchFields["Country"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("United Kingdom")
        app.buttons["home-GB"].tap()

        // Then the photos, once allowed (or straight away if they already are).
        let start = app.buttons["memoriesStart"]
        if start.waitForExistence(timeout: 5) {
            attachScreenshot(of: app, named: "memories-invite")
            start.tap()
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.matching(
                NSPredicate(format: "label CONTAINS[c] 'Allow' AND NOT (label CONTAINS[c] 'Don')"),
            ).firstMatch
            if allow.waitForExistence(timeout: 5) {
                allow.tap()
            }
        }

        // What it found, one at a time; London trips aren't offered, since it's home.
        let title = app.staticTexts["memoryTitle"]
        guard title.waitForExistence(timeout: 120) else {
            attachScreenshot(of: app, named: "memories-nothing-found")
            return XCTFail("No memories were offered")
        }
        attachScreenshot(of: app, named: "memories-first")
        XCTAssertFalse(title.label.contains("United Kingdom"), title.label)
        let first = title.label
        app.buttons["memoryNotThis"].tap()
        XCTAssertTrue(app.staticTexts["memoryTitle"].waitForExistence(timeout: 5))
        XCTAssertNotEqual(app.staticTexts["memoryTitle"].label, first)
    }
}
