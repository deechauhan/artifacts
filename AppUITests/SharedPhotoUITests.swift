import XCTest

/// Share → Artifacts (#300): a photo shared to Artifacts that it can't place in a moment opens
/// quick-log with the photo, and the keepsake keeps it.
final class SharedPhotoUITests: UITestCase {
    @MainActor
    func testASharedPhotoBecomesAKeepsakeWithIt() {
        let app = launch(["-resetState", "-sampleShare"])
        let shared = app.descendants(matching: .any)["sharedPhotos"]
        XCTAssertTrue(shared.waitForExistence(timeout: 15), "The shared photo didn't open quick-log")
        XCTAssertTrue(app.navigationBars["What did you savour?"].exists)
        attachScreenshot(of: app, named: "shared-photo")

        app.buttons["Savour a café"].tap()
        XCTAssertTrue(app.textFields["quickLogName"].waitForExistence(timeout: 5))
        addNew("Shared Café", in: app)
        seal(app, drawer: "Cafés")

        // Its page has the photo.
        openCollectionsAndWait(app)
        openDrawer(app, "Cafés")
        let page = app.navigationBars["Shared Café"]
        let card = labelled("Receipt, Shared Café", in: app, prefix: true)
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        for _ in 0 ..< 3 where !page.exists {
            card.tap()
            _ = page.waitForExistence(timeout: 4)
        }
        XCTAssertTrue(app.descendants(matching: .any)["itemPhotos"].waitForExistence(timeout: 10), "The photo wasn't kept")
        attachScreenshot(of: app, named: "shared-photo-kept")
    }
}
