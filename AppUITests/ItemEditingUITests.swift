import XCTest

/// A thing's name can be fixed after it's added; renaming to another thing's name merges them (#281).
final class ItemEditingUITests: UITestCase {
    @MainActor
    func testRenameThenMergeIntoAnotherCafe() {
        let app = launch(["-resetState", "-sampleData"])
        openCollectionsAndWait(app)
        openDrawer(app, "Cafés")
        let receipt = labelled("Receipt, Prufrock Coffee", in: app, prefix: true)
        XCTAssertTrue(receipt.waitForExistence(timeout: 10))
        receipt.tap()
        XCTAssertTrue(app.navigationBars["Prufrock Coffee"].waitForExistence(timeout: 10))

        // Fix the name.
        rename(to: "Prufrock Leather Lane", in: app)
        XCTAssertTrue(app.navigationBars["Prufrock Leather Lane"].waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "item-renamed")

        // A name another café has: offered as a merge, and back to the drawer once merged.
        rename(to: "monmouth", in: app)
        let merge = app.buttons["mergeItems"].firstMatch
        XCTAssertTrue(merge.waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "item-merge")
        merge.tap()
        XCTAssertTrue(app.navigationBars["Cafés"].waitForExistence(timeout: 10))
        XCTAssertTrue(labelled("Receipt, Prufrock", in: app, prefix: true).waitForNonExistence(timeout: 10))
    }

    @MainActor
    private func rename(to name: String, in app: XCUIApplication) {
        app.buttons["itemMenu"].tap()
        // Menu items are found by label: menus don't always carry identifiers.
        let edit = app.buttons["Edit name"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        // Alerts drop their field's identifier, and list their buttons twice.
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        // Tap the end of the text, so the deletes clear all of it.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        let current = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + name)
        app.buttons["saveItemName"].firstMatch.tap()
    }
}
