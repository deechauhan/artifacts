import XCTest

/// Search across everything (#45): one field on the Journal and in Collections, with results
/// grouped by collection.
final class SearchUITests: UITestCase {
    @MainActor
    func testSearchingTheJournalGroupsResultsByCollection() {
        let app = launch(["-resetState", "-sampleData"])
        XCTAssertTrue(app.tabBars.buttons["Journal"].waitForExistence(timeout: 10))
        search(app, for: "perfect")

        let result = app.descendants(matching: .any)["searchResult"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10), "No result for a film in the sample data")
        XCTAssertTrue(app.staticTexts["Films"].exists, "Results aren't grouped under their collection")
        attachScreenshot(of: app, named: "search-results")

        // Tapping a result opens the item.
        result.tap()
        XCTAssertTrue(app.staticTexts["itemCount"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testSearchingCollectionsFindsAnItemAndSaysWhenThereIsNone() {
        let app = launch(["-resetState", "-sampleData"])
        openCollectionsAndWait(app)
        search(app, for: "zzzz")
        XCTAssertTrue(
            app.descendants(matching: .any)["searchNoResults"].waitForExistence(timeout: 10),
            "No empty state for a search that matches nothing",
        )

        let field = app.searchFields.firstMatch
        field.clearText()
        field.typeText("past")
        XCTAssertTrue(app.descendants(matching: .any)["searchResult"].firstMatch.waitForExistence(timeout: 10))
    }

    /// Taps the search field on the current screen and types `text`.
    @MainActor
    private func search(_ app: XCUIApplication, for text: String) {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "No search field")
        field.tap()
        field.typeText(text)
    }
}

@MainActor
private extension XCUIElement {
    /// Deletes whatever is typed in the field.
    func clearText() {
        guard let text = value as? String, !text.isEmpty else { return }
        tap()
        typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: text.count))
    }
}

@MainActor
extension SearchUITests {
    /// Ask your Artifacts (#317): a question read by the on-device model (on this Mac's simulator)
    /// into chips, with only kept things as the answer.
    func testAQuestionIsAnsweredFromWhatYouveKept() throws {
        let app = launch(["-resetState", "-sampleData"])
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("films I watched this year")
        let ask = app.buttons["askButton"]
        guard ask.waitForExistence(timeout: 5) else {
            throw XCTSkip("Apple Intelligence isn't available on this simulator")
        }
        ask.tap()
        let chip = app.buttons.matching(identifier: "askChip").firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 60), "The question wasn't read")
        XCTAssertTrue(app.buttons.matching(identifier: "askAnswer").firstMatch.waitForExistence(timeout: 5), "No answer")
        attachScreenshot(of: app, named: "ask-answer")
    }
}
