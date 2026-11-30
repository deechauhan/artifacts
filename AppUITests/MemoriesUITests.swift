import XCTest

/// Memories from your photos, in the Journal (#279, #297): the first time, a sheet asks where you
/// live and whether to look through the photos; after that it's the Journal's photo-memories
/// icon. What's found appears in the Journal, one at a time, only while some are waiting. Uses
/// the photos on the simulator: a BA boarding pass, an Odeon ticket and a street sign, all taken
/// in London in the last week, and a video of a BFI IMAX ticket. Put them on a simulator with
/// `scripts/test-media/add-to-simulator.sh <udid>`.
final class MemoriesUITests: UITestCase {
    /// Starts the scan from the sheet that opens by itself, and closes it.
    @MainActor
    private func startLooking(_ app: XCUIApplication) {
        let start = app.buttons["memoriesStart"]
        if start.waitForExistence(timeout: 5) {
            start.tap()
            allowPhotos()
        }
        app.buttons["memoriesDone"].tap()
    }

    @MainActor
    private func allowPhotos() {
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] 'Allow' AND NOT (label CONTAINS[c] 'Don')"),
        ).firstMatch
        if allow.waitForExistence(timeout: 5) {
            allow.tap()
        }
    }

    /// Answers where you live with the suggestion, in the sheet that opens the first time.
    @MainActor
    private func answerHomeWithTheSuggestion(_ app: XCUIApplication) {
        let suggested = app.buttons["homeSuggested"]
        XCTAssertTrue(suggested.waitForExistence(timeout: 10), "The photo-memories sheet didn't open by itself")
        suggested.tap()
    }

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
            // It says up front that a big library takes a while, and that it carries on.
            XCTAssertTrue(labelled("A big library takes a while", in: app, prefix: true).exists)
            attachScreenshot(of: app, named: "memories-invite")
            start.tap()
            allowPhotos()
        }
        attachScreenshot(of: app, named: "memories-sheet-looking")
        app.buttons["memoriesDone"].tap()

        // What it found, in the Journal, one at a time; London trips aren't offered, since it's home.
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

        // Deal with the rest: the card goes, and the icon says it's all caught up.
        for _ in 0 ..< 10 where app.buttons["memoryNotThis"].waitForExistence(timeout: 3) {
            app.buttons["memoryNotThis"].tap()
        }
        XCTAssertFalse(app.staticTexts["memoryTitle"].waitForExistence(timeout: 2), "The card stayed with nothing to deal with")
        attachScreenshot(of: app, named: "memories-journal-clear")
        let caughtUp = app.descendants(matching: .any)["memoriesCaughtUp"]
        for _ in 0 ..< 9 where !caughtUp.exists {
            app.buttons["memoriesButton"].tap()
            if !caughtUp.waitForExistence(timeout: 10) {
                app.buttons["memoriesDone"].tap()
            }
        }
        XCTAssertTrue(caughtUp.exists, "Nothing said it was all caught up")
        attachScreenshot(of: app, named: "memories-caught-up")
    }

    /// Settings → Photo memories shows how far the scan has got, and Start over forgets it (#290).
    @MainActor
    func testSettingsShowsTheScanAndCanStartItOver() {
        let app = launch(["-resetState", "-memories"])
        answerHomeWithTheSuggestion(app)
        startLooking(app)
        XCTAssertTrue(app.staticTexts["memoryTitle"].waitForExistence(timeout: 120), "The scan found nothing")

        openPhotoMemoriesSettings(app)
        let status = app.descendants(matching: .any)["settingsScanStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "photo-memories-settings")
        XCTAssertTrue(labelled("Memories waiting", in: app, prefix: true).exists)

        app.buttons["settingsScanReset"].tap()
        app.buttons.matching(identifier: "confirmScanReset").firstMatch.tap()
        XCTAssertTrue(labelled("Not started", in: app, prefix: true).waitForExistence(timeout: 5))
    }

    /// Keeping a memory keeps its photos too (#290): the flight's boarding pass lands on the entry.
    @MainActor
    func testKeepingAMemoryKeepsItsPhotos() {
        let app = launch(["-resetState", "-memories"])
        answerHomeWithTheSuggestion(app)
        startLooking(app)
        // The icon counts what's waiting.
        let icon = app.buttons["memoriesButton"]
        XCTAssertTrue(icon.waitForExistence(timeout: 5))
        // Wait for the flight (the boarding pass), and keep it.
        let title = app.staticTexts["memoryTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 120))
        for _ in 0 ..< 6 where !title.label.contains("flight") {
            app.buttons["memoryNotThis"].tap()
            _ = title.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(title.label.contains("flight"), "No flight memory: \(title.label)")
        app.buttons["memoryKeep"].tap()

        // It's in the Airlines drawer, and its page has the photo.
        openCollectionsAndWait(app)
        openDrawer(app, "Airlines")
        let card = labelled("Boarding pass", in: app, prefix: true)
        XCTAssertTrue(card.waitForExistence(timeout: 10), "The kept flight isn't in Airlines")
        // A log drawer's riffle starts on its year guide card: the first tap brings the flight to
        // the front, the next lifts it out.
        let page = app.navigationBars["British Airways"]
        for _ in 0 ..< 3 where !page.exists {
            card.tap()
            _ = page.waitForExistence(timeout: 4)
        }
        XCTAssertTrue(page.exists, "The thing's page didn't open")
        let photos = app.descendants(matching: .any)["itemPhotos"]
        XCTAssertTrue(photos.waitForExistence(timeout: 30), "The memory's photo wasn't kept")
        attachScreenshot(of: app, named: "memory-kept-with-photo")

        // With one photo it's the cover already; choosing it makes the choice stick, which a
        // second long-press shows by offering to go back to the newest.
        let photo = labelled("Photo, ", in: app, prefix: true)
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        XCTAssertTrue(photo.label.hasSuffix(", the cover"), photo.label)

        // Tapping it opens it full size (#298), and the close button brings the page back.
        photo.tap()
        let viewer = app.descendants(matching: .any)["photoViewerImage"]
        XCTAssertTrue(viewer.waitForExistence(timeout: 5), "The photo didn't open full size")
        viewer.doubleTap()
        attachScreenshot(of: app, named: "photo-full-size-zoomed")
        viewer.doubleTap()
        app.buttons["photoViewerClose"].tap()
        XCTAssertTrue(page.waitForExistence(timeout: 5), "Closing the photo didn't go back to the page")
        photo.press(forDuration: 1.0)
        let choose = app.buttons["Use as the cover"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5), "No way to choose a cover")
        choose.tap()
        photo.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["Back to the newest photo"].waitForExistence(timeout: 5))
        app.buttons["Back to the newest photo"].tap()
        // And back on the drawer's card, the same photo is stuck on a corner (#282).
        app.navigationBars["British Airways"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Airlines"].waitForExistence(timeout: 10))
        attachScreenshot(of: app, named: "cover-on-the-card")
    }

    /// A video is a memory too (#299): the scan reads frames of the IMAX ticket video on the
    /// simulator, and keeping it keeps the whole video, which plays on the film's page.
    @MainActor
    func testAVideoIsKeptWholeAndPlays() {
        let app = launch(["-resetState", "-memories"])
        answerHomeWithTheSuggestion(app)
        startLooking(app)
        let title = app.staticTexts["memoryTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 120))
        for _ in 0 ..< 8 where !title.label.contains("Oppenheimer") {
            app.buttons["memoryNotThis"].tap()
            _ = title.waitForExistence(timeout: 10)
        }
        XCTAssertTrue(title.label.contains("Oppenheimer"), "The video wasn't offered: \(title.label)")
        attachScreenshot(of: app, named: "memory-from-a-video")
        app.buttons["memoryKeep"].tap()

        openCollectionsAndWait(app)
        openDrawer(app, "Films")
        let card = labelled("Ticket stub, Oppenheimer", in: app, prefix: true)
        XCTAssertTrue(card.waitForExistence(timeout: 10), "The kept film isn't in Films")
        let page = app.navigationBars["Oppenheimer"]
        for _ in 0 ..< 3 where !page.exists {
            card.tap()
            _ = page.waitForExistence(timeout: 4)
        }
        XCTAssertTrue(page.exists, "The film's page didn't open")
        let video = labelled("Video, ", in: app, prefix: true)
        XCTAssertTrue(video.waitForExistence(timeout: 60), "The video wasn't kept")
        attachScreenshot(of: app, named: "video-kept")
        video.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["photoViewerVideo"].waitForExistence(timeout: 10),
            "The video didn't open to play",
        )
        sleep(2)
        attachScreenshot(of: app, named: "video-playing")
        app.buttons["photoViewerClose"].tap()
        XCTAssertTrue(page.waitForExistence(timeout: 5))
    }

    /// Places in your photos (#309): every country the photos were taken in, why each trip is or
    /// isn't offered, and a way to add one from there. The simulator's Iceland photos are a trip.
    @MainActor
    func testPlacesInYourPhotosSaysWhyAndCanAddATrip() {
        let app = launch(["-resetState", "-memories"])
        answerHomeWithTheSuggestion(app)
        startLooking(app)
        XCTAssertTrue(app.staticTexts["memoryTitle"].waitForExistence(timeout: 120), "The scan found nothing")

        app.buttons["memoriesButton"].tap()
        let places = app.buttons["memoriesPlaces"]
        for _ in 0 ..< 4 where !places.isHittable {
            app.swipeUp()
        }
        places.tap()
        let iceland = app.buttons["placesCountry-IS"]
        XCTAssertTrue(iceland.waitForExistence(timeout: 30), "Iceland isn't among the places")
        XCTAssertTrue(iceland.label.contains("waiting in the Journal"), iceland.label)
        attachScreenshot(of: app, named: "places-in-photos")
        iceland.tap()
        let add = app.buttons["placesAddTrip"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        let kept = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'already kept'")).firstMatch
        XCTAssertTrue(kept.waitForExistence(timeout: 20), "Adding the trip didn't keep it")
        attachScreenshot(of: app, named: "places-trip-added")

        // On the Atlas map, the trip's city is pinned with its own photos (#50).
        // Back through the country and the list to the sheet, and close it.
        let done = app.buttons["memoriesDone"].firstMatch
        for _ in 0 ..< 3 where !done.exists {
            app.navigationBars.buttons.firstMatch.tap()
            _ = done.waitForExistence(timeout: 2)
        }
        done.tap()
        app.tabBars.buttons["Atlas"].tap()
        let style = app.buttons["atlasStyleMenu"]
        XCTAssertTrue(style.waitForExistence(timeout: 10))
        style.tap()
        app.buttons["Map"].tap()
        let pinned = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'atlasCluster' OR identifier == 'atlasPin'"),
        ).firstMatch
        XCTAssertTrue(pinned.waitForExistence(timeout: 15), "The kept trip isn't on the map")
        sleep(2)
        attachScreenshot(of: app, named: "atlas-photo-stack")
    }

    /// Photos without a place (#332): the simulator's 12 camera photos from May 2024 (no GPS, some
    /// with Californian road signs) are a run to ask about, with a guess from what they show.
    @MainActor
    func testPhotosWithoutAPlaceAreGuessedAndKept() {
        let app = launch(["-resetState", "-memories"])
        answerHomeWithTheSuggestion(app)
        startLooking(app)
        XCTAssertTrue(app.staticTexts["memoryTitle"].waitForExistence(timeout: 120), "The scan found nothing")
        app.buttons["memoriesButton"].tap()
        let places = app.buttons["memoriesPlaces"]
        for _ in 0 ..< 4 where !places.isHittable {
            app.swipeUp()
        }
        places.tap()
        let unplaced = labelled("12 photos without a place", in: app)
        XCTAssertTrue(unplaced.waitForExistence(timeout: 30), "The camera photos aren't asked about")
        let guess = app.staticTexts["placeGuess"]
        let ask = app.buttons["placeWhere"]
        XCTAssertTrue(guess.waitForExistence(timeout: 90) || ask.exists, "No guess and no way to say where")
        attachScreenshot(of: app, named: "photos-without-a-place")
        if guess.exists {
            XCTAssertTrue(guess.label.contains("United States"), guess.label)
            app.buttons["placeGuessYes"].tap()
        } else {
            ask.tap()
            let search = app.searchFields["Country"]
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            search.tap()
            search.typeText("United States")
            app.buttons["home-US"].tap()
        }
        XCTAssertTrue(unplaced.waitForNonExistence(timeout: 10), "Keeping it didn't make it a trip")
        XCTAssertTrue(app.buttons["placesCountry-US"].waitForExistence(timeout: 10), "The trip isn't among the places")
        attachScreenshot(of: app, named: "photos-without-a-place-kept")
    }
}
