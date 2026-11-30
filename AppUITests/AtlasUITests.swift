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
        // The globe as a poster to share (#322).
        app.buttons["atlasShareGlobe"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["atlasPoster"].waitForExistence(timeout: 5), "No poster")
        XCTAssertTrue(app.buttons["atlasPosterShare"].waitForExistence(timeout: 10), "The poster wasn't drawn to share")
        attachScreenshot(of: app, named: "atlas-poster")
        app.buttons["Done"].tap()

        // Unroll the globe into the map (#339): the map shows what the globe faced (Asia, after
        // the swipe), where places are pinned.
        app.buttons["atlasUnroll"].tap()
        XCTAssertTrue(globe.waitForNonExistence(timeout: 5), "The globe didn't unroll into the map")
        let pinned = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'atlasCluster' OR identifier == 'atlasPin'"),
        ).firstMatch
        XCTAssertTrue(pinned.waitForExistence(timeout: 15), "Nothing pinned on the unrolled map")
        attachScreenshot(of: app, named: "atlas-map")

        menu.tap()
        app.buttons["Satellite"].firstMatch.tap()
        sleep(3)
        attachScreenshot(of: app, named: "atlas-satellite")
        // And roll it back up.
        app.buttons["atlasRollUp"].tap()
        XCTAssertTrue(globe.waitForExistence(timeout: 5), "The map didn't roll back up into the globe")

        // Zoomed in, the dots grow.
        globe.pinch(withScale: 3, velocity: 2)
        attachScreenshot(of: app, named: "atlas-globe-zoomed")
        // Trip routes (#321) are on by default, and come off from the menu.
        // The menu row carries a line saying what it does, so it's found by how its label starts.
        let routes = labelled("Trip routes", in: app, prefix: true)
        menu.tap()
        XCTAssertTrue(routes.waitForExistence(timeout: 5), "No trip routes in the menu, with a trip to draw")
        routes.tap()
        menu.tap()
        XCTAssertTrue(routes.waitForExistence(timeout: 5))
        routes.tap()
    }

    /// Watch your map fill (#320, #338): Through time opens at your first month and plays on to
    /// now by itself, the date large on its card and the headline counting; it exports as a video,
    /// and put away it's everything again.
    @MainActor
    func testThroughTheYearsTheMapFillsUp() {
        let app = launch(["-resetState", "-sampleData"])
        app.tabBars.buttons["Atlas"].tap()
        let headline = app.staticTexts["atlasHeadline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 10))
        let everything = headline.label
        app.buttons["atlasTimelineButton"].tap()
        let slider = app.sliders["atlasTimelineSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5), "No slider through time")
        let date = app.staticTexts["atlasTimelineDate"]
        XCTAssertTrue(date.waitForExistence(timeout: 5))
        let first = date.label
        attachScreenshot(of: app, named: "atlas-first-month")
        // It plays by itself: the date moves on.
        let movedOn = NSPredicate(format: "label != %@", first)
        expectation(for: movedOn, evaluatedWith: date)
        waitForExpectations(timeout: 15)
        attachScreenshot(of: app, named: "atlas-months-playing")
        // Out as a video.
        app.buttons["atlasTimelineMenu"].tap()
        app.buttons["atlasTimelineExport"].tap()
        XCTAssertTrue(app.buttons["atlasTimelapseShare"].waitForExistence(timeout: 60), "The video wasn't made")
        attachScreenshot(of: app, named: "atlas-timelapse")
        app.buttons["Done"].tap()
        // Put away, it's everything again.
        app.buttons["atlasTimelineButton"].tap()
        XCTAssertTrue(slider.waitForNonExistence(timeout: 5))
        XCTAssertEqual(headline.label, everything)
    }
}
