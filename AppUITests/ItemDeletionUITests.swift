import XCTest

/// Deleting a thing itself, not just one of its entries (#260).
final class ItemDeletionUITests: UITestCase {
    /// A thing itself can be deleted from its page, with what goes with it said first (#260).
    @MainActor
    func testAThingIsDeletedFromItsPage() {
        let app = launch(["-resetState", "-sampleData"])
        openCollectionsAndWait(app)
        openDrawer(app, "Cafés")
        let receipt = labelled("Receipt, Prufrock Coffee", in: app, prefix: true)
        XCTAssertTrue(receipt.waitForExistence(timeout: 10))
        receipt.tap()
        XCTAssertTrue(app.navigationBars["Prufrock Coffee"].waitForExistence(timeout: 10))

        app.buttons["itemMenu"].tap()
        let delete = app.buttons["deleteItem"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        // The dialog's button is listed twice in the accessibility tree.
        let confirm = app.buttons["confirmDeleteItem"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Delete Prufrock Coffee?"].exists)
        attachScreenshot(of: app, named: "delete-item-confirm")
        confirm.tap()

        // Back in the drawer, and it's gone.
        XCTAssertTrue(app.navigationBars["Cafés"].waitForExistence(timeout: 10))
        XCTAssertTrue(labelled("Receipt, Prufrock Coffee", in: app, prefix: true).waitForNonExistence(timeout: 10))
    }
}
