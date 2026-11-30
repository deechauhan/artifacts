import XCTest

/// The Atlas tab (#49): a world map that fills with plum ink as countries are stamped.
final class AtlasUITests: UITestCase {
    @MainActor
    func testTheAtlasFillsWithTheCountriesYouStamp() {
        let app = launch(["-resetState"])
        // Nothing stamped: a ghost line, never a bare 0.
        app.tabBars.buttons["Atlas"].tap()
        let headline = app.staticTexts["atlasHeadline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 10), "No headline over the Atlas")
        XCTAssertEqual(headline.label, "Your countries will fill with ink here")
        attachScreenshot(of: app, named: "atlas-empty")

        // Stamp Japan in the Countries drawer; the Atlas counts it.
        openCollectionsAndWait(app)
        openDrawer(app, "Countries")
        let search = app.textFields["stampSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("Japan\n")
        XCTAssertTrue(labelled("1 of 195 countries, 1 percent", in: app).waitForExistence(timeout: 5))
        app.navigationBars["Countries"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Countries"].waitForNonExistence(timeout: 10))

        app.tabBars.buttons["Atlas"].tap()
        XCTAssertTrue(app.staticTexts["atlasHeadline"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["atlasHeadline"].label, "1 country · 1% of the world")
        attachScreenshot(of: app, named: "atlas-japan")
    }

    @MainActor
    func testTheFilterSheetNarrowsTheMapAndResets() {
        let app = launch(["-resetState"])
        app.tabBars.buttons["Atlas"].tap()
        let button = app.buttons["atlasFilterButton"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "No filter button on the Atlas")
        XCTAssertEqual(button.label, "Filter, off")
        button.tap()

        // Pick a collection: one filter on, and the map says nothing matches.
        let cafes = app.buttons["atlasFilterCollection-Cafés"]
        XCTAssertTrue(cafes.waitForExistence(timeout: 5))
        let footer = app.staticTexts["atlasFilterStatus"]
        XCTAssertEqual(footer.label, "Showing everything.")
        cafes.tap()
        XCTAssertEqual(footer.label, "1 filter on.")
        attachScreenshot(of: app, named: "atlas-filters")

        // Reset puts it back.
        app.buttons["atlasFilterReset"].tap()
        XCTAssertEqual(footer.label, "Showing everything.")
        cafes.tap()
        app.buttons["atlasFilterDone"].tap()
        XCTAssertTrue(app.staticTexts["atlasHeadline"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["atlasHeadline"].label, "Nothing matches these filters")
        XCTAssertEqual(button.label, "Filter, 1 filter on.")
    }

    /// The Atlas's styles (#307): the globe by default, in each of its colours, then Apple's map
    /// and satellite, with every place pinned (grouped into bubbles when zoomed out).
    @MainActor
    func testTheAtlasHasAGlobeInColoursAMapAndSatellite() {
        // Places with positions to pin, round the world.
        let app = launch(["-resetState", "-sampleData", "-stressPlaces", "400", "-sampleTrip"])
        app.tabBars.buttons["Atlas"].tap()
        let globe = app.descendants(matching: .any)["atlasGlobe"]
        XCTAssertTrue(globe.waitForExistence(timeout: 10), "The Atlas didn't open on the globe")
        XCTAssertTrue(globe.label.contains("places on the globe"), globe.label)
        XCTAssertFalse(globe.label.contains(" 0 places"), globe.label)
        // Night is the default colours.
        attachScreenshot(of: app, named: "atlas-globe-night")
        globe.swipeLeft()
        attachScreenshot(of: app, named: "atlas-globe-rolled")

        let menu = app.buttons["atlasStyleMenu"]
        for theme in ["Paper", "Ocean", "Pop"] {
            menu.tap()
            let option = app.buttons[theme]
            XCTAssertTrue(option.waitForExistence(timeout: 5), "No \(theme) colours")
            option.tap()
            attachScreenshot(of: app, named: "atlas-globe-\(theme.lowercased())")
        }
        globe.pinch(withScale: 3, velocity: 2)
        attachScreenshot(of: app, named: "atlas-globe-zoomed")
        // Trip routes (#321) are on by default, and come off from the menu.
        menu.tap()
        XCTAssertTrue(app.switches["atlasRoutesToggle"].waitForExistence(timeout: 5) || app.buttons["Trip routes"].exists)
        app.buttons["Trip routes"].firstMatch.tap()
        menu.tap()
        app.buttons["Trip routes"].firstMatch.tap()

        // The globe as a poster to share (#322).
        app.buttons["atlasShareGlobe"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["atlasPoster"].waitForExistence(timeout: 5), "No poster")
        XCTAssertTrue(app.buttons["atlasPosterShare"].waitForExistence(timeout: 10), "The poster wasn't drawn to share")
        attachScreenshot(of: app, named: "atlas-poster")
        app.buttons["Done"].tap()

        // Unroll the globe into the map (#339).
        app.buttons["atlasUnroll"].tap()
        XCTAssertTrue(globe.waitForNonExistence(timeout: 5), "The globe didn't unroll into the map")
        let pinned = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'atlasCluster' OR identifier == 'atlasPin'"),
        ).firstMatch
        XCTAssertTrue(pinned.waitForExistence(timeout: 15), "Nothing pinned on the zoomed-out map")
        attachScreenshot(of: app, named: "atlas-map")

        menu.tap()
        app.buttons["Satellite"].firstMatch.tap()
        sleep(3)
        attachScreenshot(of: app, named: "atlas-satellite")
        // And roll it back up.
        app.buttons["atlasRollUp"].tap()
        XCTAssertTrue(globe.waitForExistence(timeout: 5), "The map didn't roll back up into the globe")
    }

    /// Watch your map fill (#320): the slider starts at your first year and the headline follows;
    /// Play runs on to now.
    @MainActor
    func testThroughTheYearsTheMapFillsUp() {
        let app = launch(["-resetState", "-sampleData"])
        app.tabBars.buttons["Atlas"].tap()
        let headline = app.staticTexts["atlasHeadline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 10))
        let everything = headline.label
        app.buttons["atlasStyleMenu"].tap()
        app.buttons["Through time"].tap()
        let slider = app.sliders["atlasTimelineSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5), "No year slider")
        XCTAssertTrue(headline.label.hasPrefix("By "), headline.label)
        let first = headline.label
        attachScreenshot(of: app, named: "atlas-first-year")
        app.buttons["atlasTimelinePlay"].tap()
        // A beat a year: the sample data spans about four years.
        let caughtUp = NSPredicate(format: "label != %@", first)
        expectation(for: caughtUp, evaluatedWith: headline)
        waitForExpectations(timeout: 10)
        attachScreenshot(of: app, named: "atlas-years-playing")
        // By month, the date large in the corner (#338), and out as a video.
        XCTAssertTrue(app.staticTexts["atlasTimelineDate"].exists)
        app.buttons["atlasTimelineMenu"].tap()
        app.buttons["atlasTimelineExport"].tap()
        XCTAssertTrue(app.buttons["atlasTimelapseShare"].waitForExistence(timeout: 60), "The video wasn't made")
        attachScreenshot(of: app, named: "atlas-timelapse")
        app.buttons["Done"].tap()
        // Put away, it's everything again.
        app.buttons["atlasStyleMenu"].tap()
        app.buttons["Through time"].tap()
        XCTAssertTrue(slider.waitForNonExistence(timeout: 5))
        XCTAssertEqual(headline.label, everything)
    }
}
