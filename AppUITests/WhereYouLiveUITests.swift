import XCTest

/// Settings → Where you live (#275): choose a home, then move, keeping the old home for old photos.
final class WhereYouLiveUITests: UITestCase {
    @MainActor
    func testChoosingAHomeAndMoving() {
        let app = launch(["-resetState"])
        let settings = app.buttons["settingsButton"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let link = app.buttons["whereYouLiveLink"]
        for _ in 0 ..< 4 where !link.isHittable {
            app.swipeUp()
        }
        link.tap()

        app.buttons["homeChoose"].tap()
        pick("United Kingdom", code: "GB", in: app)
        attachScreenshot(of: app, named: "where-you-live-chosen")
        XCTAssertTrue(app.descendants(matching: .any)["homeRow-GB"].waitForExistence(timeout: 5))

        app.buttons["homeMoved"].tap()
        app.buttons["moveCountry"].tap()
        pick("Germany", code: "DE", in: app)
        app.buttons["moveSave"].tap()

        // Germany is home now, and the UK is kept as an earlier home.
        XCTAssertTrue(app.descendants(matching: .any)["homeRow-DE"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["homeRow-GB"].exists)
        attachScreenshot(of: app, named: "where-you-live")
    }

    @MainActor
    private func pick(_ name: String, code: String, in app: XCUIApplication) {
        let search = app.searchFields["Country"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText(name)
        let row = app.buttons["home-\(code)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
    }
}
