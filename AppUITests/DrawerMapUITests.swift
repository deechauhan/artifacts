import XCTest

/// Where things are: a drawer's places on a map, a thing's page with its own little map, and from
/// there the thing on the Atlas among everything else.
final class DrawerMapUITests: UITestCase {
    @MainActor
    func testADrawersPlacesAreOnAMapThatLeadsToTheAtlas() {
        // Cafés pinned round the world.
        let app = launch(["-resetState", "-sampleData", "-stressPlaces", "20"])
        openCollectionsAndWait(app)
        openDrawer(app, "Cafés")
        app.buttons["drawerSpread"].tap()

        // The spread says how many are on the map, and opens it.
        let link = app.buttons["drawerMapLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 10), "No way to see the drawer's places on a map")
        XCTAssertTrue(link.label.contains("on the map"), link.label)
        link.tap()
        XCTAssertTrue(app.descendants(matching: .any)["drawerMap"].waitForExistence(timeout: 10))
        let pins = app.descendants(matching: .any).matching(identifier: "atlasPin")
        XCTAssertTrue(pins.firstMatch.waitForExistence(timeout: 15), "Nothing pinned on the drawer's map")
        attachScreenshot(of: app, named: "drawer-map")
        // One well inside the screen, clear of the bars.
        let screen = app.windows.firstMatch.frame
        let pin = pins.allElementsBoundByIndex.first {
            $0.isHittable && $0.frame.minY > screen.minY + 140 && $0.frame.maxY < screen.maxY - 220
                && $0.frame.minX > 10 && $0.frame.maxX < screen.maxX - 10
        }
        XCTAssertNotNil(pin, "No pin in clear view")
        pin?.tap()
        let card = app.descendants(matching: .any)["drawerMapCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "Tapping a pin showed no card")
        card.tap()

        // Its page has its own map; tapping that shows it on the Atlas, its card up.
        let place = app.descendants(matching: .any)["itemPlaceMap"]
        XCTAssertTrue(place.waitForExistence(timeout: 10), "The café's page has no map")
        attachScreenshot(of: app, named: "item-place")
        place.tap()
        XCTAssertTrue(app.tabBars.buttons["Atlas"].isSelected || app.tabBars.buttons["Atlas"].waitForExistence(timeout: 1))
        XCTAssertTrue(
            app.staticTexts["atlasPinSummary"].waitForExistence(timeout: 10),
            "The Atlas didn't open on the café",
        )
        attachScreenshot(of: app, named: "atlas-on-the-place")
    }
}
