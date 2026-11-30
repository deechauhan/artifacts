import XCTest

/// Shared setup and helpers for the app's UI tests: launching with test-only arguments,
/// screenshots, finding elements by label and working the Collections cabinet.
class UITestCase: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Scrolls the frontmost form until `element` is on screen (form rows load lazily).
    @MainActor
    func scrollUntilVisible(_ element: XCUIElement, in app: XCUIApplication, attempts: Int = 6) {
        for _ in 0 ..< attempts where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(element.waitForExistence(timeout: 5), "\(element) never scrolled into view")
    }

    /// Turns the cabinet to `name`'s drawer and taps it open, unless it's open already. Drawers
    /// open from the cabinet, so this leaves the chest first if it's showing.
    @MainActor
    func openDrawer(_ app: XCUIApplication, _ name: String) {
        guard !app.navigationBars[name].exists else { return }
        let done = app.buttons["cabinetButton"]
        for _ in 0 ..< 3 where done.exists {
            done.tap()
            _ = done.waitForNonExistence(timeout: 4)
        }
        let knob = app.buttons["Turn to \(name)"]
        XCTAssertTrue(knob.waitForExistence(timeout: 10), "No knob for \(name)")
        knob.tap()
        XCTAssertTrue(waitUntilSelected(knob, true), "The cabinet didn't turn to \(name)")
        // Tapping the front drawer, in the middle of the drum, opens it.
        let front = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        for _ in 0 ..< 2 where !app.navigationBars[name].exists {
            front.tap()
            _ = app.navigationBars[name].waitForExistence(timeout: 5)
        }
        XCTAssertTrue(app.navigationBars[name].exists, "The \(name) drawer didn't open")
    }

    /// Opens Customise from a collection drawer's context menu (long press).
    @MainActor
    func customiseFromMenu(_ app: XCUIApplication, _ name: String) {
        openDrawerMenu(app, name)
        app.buttons["Customise"].tap()
        XCTAssertTrue(app.navigationBars["Edit collection"].waitForExistence(timeout: 15))
    }

    /// Opens `name`'s drawer and its Customise sheet from the drawer's More menu.
    @MainActor
    func customise(_ app: XCUIApplication, _ name: String) {
        openDrawer(app, name)
        drawerAction(app, "Customise")
        XCTAssertTrue(app.navigationBars["Edit collection"].waitForExistence(timeout: 15))
    }

    /// Opens the open drawer's More menu and picks `label` (menu items are found by label: menus
    /// don't always carry identifiers).
    @MainActor
    func drawerAction(_ app: XCUIApplication, _ label: String) {
        let more = app.buttons["drawerMore"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), "No More menu on the drawer")
        let item = app.buttons[label]
        for _ in 0 ..< 3 where !item.exists {
            more.tap()
            _ = item.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(item.exists, "No \(label) in the drawer's menu")
        item.tap()
    }

    /// Whether the open drawer's More menu offers `label` (and closes the menu again).
    @MainActor
    func drawerOffers(_ app: XCUIApplication, _ label: String) -> Bool {
        let more = app.buttons["drawerMore"]
        guard more.waitForExistence(timeout: 10) else { return false }
        more.tap()
        let offered = app.buttons[label].waitForExistence(timeout: 3)
        // Tap away to close the menu.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        return offered
    }

    /// Turns the cabinet to `name`'s drawer and holds it until its menu shows (the cabinet's
    /// front drawer has the hold menu; in the chest a hold carries the drawer instead). A press
    /// that lands while the drum is still settling starts no menu, so it's retried once.
    @MainActor
    func openDrawerMenu(_ app: XCUIApplication, _ name: String) {
        let done = app.buttons["cabinetButton"]
        for _ in 0 ..< 3 where done.exists {
            done.tap()
            _ = done.waitForNonExistence(timeout: 4)
        }
        let knob = app.buttons["Turn to \(name)"]
        XCTAssertTrue(knob.waitForExistence(timeout: 10), "No knob for \(name)")
        knob.tap()
        XCTAssertTrue(waitUntilSelected(knob, true), "The cabinet didn't turn to \(name)")
        let front = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        let customise = app.buttons["Customise"]
        for _ in 0 ..< 2 where !customise.exists {
            front.press(forDuration: 1.2)
            _ = customise.waitForExistence(timeout: 4)
        }
        XCTAssertTrue(customise.exists, "The menu did not appear for \(name)")
    }

    /// Waits until `element`'s selected state is `selected` (rows expose `.isSelected`).
    @MainActor
    func waitUntilSelected(_ element: XCUIElement, _ selected: Bool, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "isSelected == %@", NSNumber(value: selected))
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Taps Save in the collection editor once it's enabled: it only enables when the typed name
    /// has reached the form, and a tap before that is silently ignored.
    @MainActor
    func tapSaveCollection(_ app: XCUIApplication, timeout: TimeInterval = 5) {
        let save = app.buttons["saveCollectionButton"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: save)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: timeout), .completed, "Save never enabled")
        save.tap()
    }

    /// The first element of any type whose accessibility label is (or starts with) `label`.
    @MainActor
    func labelled(_ label: String, in app: XCUIApplication, prefix: Bool = false) -> XCUIElement {
        let format = prefix ? "label BEGINSWITH %@" : "label == %@"
        return app.descendants(matching: .any).matching(NSPredicate(format: format, label)).firstMatch
    }

    /// Scrolls the cabinet until `element` can be tapped, up or down depending on where it is.
    /// The cabinet isn't lazy, so off-screen drawers exist and report their frames.
    @MainActor
    func bringIntoView(_ element: XCUIElement, in app: XCUIApplication, attempts: Int = 8) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element) missing")
        let screen = app.windows.firstMatch.frame
        // Keep clear of the tab bar and the savour pill at the bottom, which float over content.
        let floor = screen.maxY - 220
        for _ in 0 ..< attempts where !element.isHittable || element.frame.maxY > floor {
            if element.frame.midY < screen.midY {
                app.swipeDown()
            } else {
                app.swipeUp()
            }
        }
        XCTAssertTrue(element.isHittable, "\(element) never came into view")
    }

    /// Switches to Collections and waits until the turning cabinet has loaded, so toolbar taps
    /// don't land mid tab-transition (they're dropped while the glass toolbar is animating).
    /// VoiceOver (and so XCUITest) sees the cabinet as a list of "<name> drawer" buttons.
    @MainActor
    func openCollectionsAndWait(_ app: XCUIApplication) {
        app.tabBars.buttons["Collections"].tap()
        XCTAssertTrue(app.navigationBars["Collections"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Cafés drawer"].waitForExistence(timeout: 10))
        let newButton = app.buttons["newCollectionButton"]
        XCTAssertTrue(newButton.waitForExistence(timeout: 10))
        XCTAssertTrue(newButton.isHittable)
    }

    /// Switches the cabinet to the whole chest of drawers (the grid), where every drawer shows its
    /// name, stat and context menu. Does nothing if the chest is already showing.
    @MainActor
    func openChest(_ app: XCUIApplication) {
        let allDrawers = app.buttons["allDrawersButton"]
        let done = app.buttons["cabinetButton"]
        // A toolbar tap is dropped while the glass toolbar is still animating (after a sheet
        // closes, say), so tap again until the chest is really showing.
        for _ in 0 ..< 3 where !done.exists {
            if allDrawers.waitForExistence(timeout: 3) {
                allDrawers.tap()
            }
            _ = done.waitForExistence(timeout: 4)
        }
        XCTAssertTrue(done.exists, "The chest didn't open")
        XCTAssertTrue(app.staticTexts["Cafés"].waitForExistence(timeout: 10), "The chest has no Cafés drawer")
    }

    @MainActor
    func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        // UI tests never touch the on-disk store or the network for films (`-sampleFilms`), and
        // skip first-launch onboarding unless a test is about it (`-onboarding`).
        let onboarding = arguments.contains("-onboarding") ? [] : ["-skipOnboarding"]
        // The Journal's memories card (#279) only for tests about it: it asks where you live.
        let memories = arguments.contains("-memories") ? [] : ["-skipMemories"]
        app.launchArguments = arguments + ["-inMemoryStore", "-disableTips", "-sampleFilms"] + onboarding + memories
        app.launch()
        return app
    }

    /// Opens Look back from the Collections toolbar. It's a secondary action, so it sits in the
    /// toolbar's "More" menu, whose items are found by label (the menu doesn't carry identifiers).
    @MainActor
    func openLookBack(_ app: XCUIApplication) {
        let more = app.navigationBars["Collections"].buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), "No overflow menu on Collections")
        more.tap()
        let lookBack = app.buttons["Look back"]
        XCTAssertTrue(lookBack.waitForExistence(timeout: 5), "No way to look back from Collections")
        lookBack.tap()
    }

    /// Opens Settings from the Journal's toolbar.
    @MainActor
    func openSettings(_ app: XCUIApplication) {
        let settings = app.buttons["settingsButton"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
    }

    /// Settings → Photo memories (#290), scrolling to the row: Settings is a lazy list.
    @MainActor
    func openPhotoMemoriesSettings(_ app: XCUIApplication) {
        openSettings(app)
        let link = app.buttons["photoMemoriesLink"]
        for _ in 0 ..< 6 where !link.waitForExistence(timeout: 1) {
            app.swipeUp()
        }
        XCTAssertTrue(link.waitForExistence(timeout: 10), "No Photo memories in Settings")
        link.tap()
    }

    @MainActor
    func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: - Quick-log steps shared by the quick-log and rating tests

    /// Opens quick-log from the pill and draws `blank` from the grid ("Savour a café").
    @MainActor
    func draw(_ blank: String, in app: XCUIApplication) {
        let pill = app.buttons["quickLogButton"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        pill.tap()
        XCTAssertTrue(app.navigationBars["What did you savour?"].waitForExistence(timeout: 10))
        app.buttons[blank].tap()
        XCTAssertTrue(app.textFields["quickLogName"].waitForExistence(timeout: 5))
    }

    /// Types a new name and adds it by hand.
    @MainActor
    func addNew(_ name: String, in app: XCUIApplication) {
        let field = app.textFields["quickLogName"]
        field.tap()
        field.typeText(name)
        let add = app.buttons["quickLogAddNew"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
    }

    /// Holds the ā and waits for the toast.
    @MainActor
    func seal(_ app: XCUIApplication, drawer: String) {
        let seal = app.descendants(matching: .any)["sealButton"]
        XCTAssertTrue(seal.waitForExistence(timeout: 5))
        seal.press(forDuration: 1.2)
        // The sheet closes, then the toast shows over the app.
        XCTAssertTrue(app.textFields["quickLogNote"].waitForNonExistence(timeout: 10), "The sheet didn't close after sealing")
        let toast = app.descendants(matching: .any)["savouredToast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 10), "No toast after sealing")
        XCTAssertTrue(toast.label.hasPrefix("Savoured in "), toast.label)
        XCTAssertTrue(toast.label.hasSuffix("it's in your \(drawer) drawer"), toast.label)
    }
}
