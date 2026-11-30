import XCTest

/// A thing with no photo of its own can have a picture from Wikimedia Commons, credited (#282).
final class ThingPictureUITests: UITestCase {
    @MainActor
    func testFindAPictureKeepsItWithItsCredit() {
        let app = launch(["-resetState", "-sampleData", "-samplePictures"])
        openCollectionsAndWait(app)
        openDrawer(app, "Airlines")
        let pass = labelled("Boarding pass, British Airways", in: app, prefix: true)
        XCTAssertTrue(pass.waitForExistence(timeout: 10))
        // A log drawer's riffle starts on its year guide card: the first tap brings the flight to
        // the front, the next lifts it out.
        let page = app.navigationBars["British Airways"]
        for _ in 0 ..< 3 where !page.exists {
            pass.tap()
            _ = page.waitForExistence(timeout: 4)
        }
        XCTAssertTrue(page.exists, "The thing's page didn't open")

        let find = app.buttons["findPicture"].firstMatch
        bringIntoView(find, in: app)
        XCTAssertTrue(find.waitForExistence(timeout: 5))
        find.tap()
        let choice = app.buttons["pictureChoice"].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 10))
        attachScreenshot(of: app, named: "picture-finder")
        choice.tap()

        // Kept: its credit shows on the thing's page, and Find a picture gives way to it.
        let credit = app.descendants(matching: .any)["pictureCredit"].firstMatch
        XCTAssertTrue(credit.waitForExistence(timeout: 10))
        XCTAssertTrue(credit.label.contains("A sample, CC0, Wikimedia Commons"), credit.label)
        XCTAssertFalse(app.buttons["findPicture"].exists)
        attachScreenshot(of: app, named: "picture-kept")
    }
}
