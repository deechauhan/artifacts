import XCTest

/// Xcode's accessibility audit over the main screens (#74): every control described, hit regions
/// big enough, traits right, text that grows with Dynamic Type and isn't clipped, at the default
/// size and at the largest accessibility size. Contrast is left to the design review: the
/// palette (CONCEPT.md) is a design decision, and glass over moving content reads differently on
/// every frame.
final class AccessibilityUITests: UITestCase {
    /// What's checked at each size (#74). Whether text grows with Dynamic Type, and whether it's
    /// clipped, are judged at the largest size, where the app really lays out large text: at the
    /// default size the audit can only predict them from the small layout, and its predictions
    /// miss what the layout does as text grows (a grid dropping to fewer columns, a row of buttons
    /// stacking). Everything else is judged at both.
    private func audits(at size: String) -> XCUIAccessibilityAuditType {
        let always: XCUIAccessibilityAuditType = [.sufficientElementDescription, .hitRegion, .trait, .elementDetection]
        return size == "default" ? always : always.union([.dynamicType, .textClipped])
    }

    @MainActor
    func testTheMainScreensPassTheAccessibilityAudit() throws {
        let app = launch(["-resetState"])
        try auditMainScreens(app, size: "default")
    }

    @MainActor
    func testTheMainScreensPassTheAuditAtTheLargestTextSize() throws {
        let app = launch([
            "-resetState",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ])
        try auditMainScreens(app, size: "ax5")
    }

    @MainActor
    func testTheRestOfTheAppPassesTheAccessibilityAudit() throws {
        let app = launch(["-resetState", "-sampleData", "-stressPlaces", "20", "-sampleTrip"])
        try auditTheRest(app, size: "default")
    }

    @MainActor
    func testTheRestOfTheAppPassesTheAuditAtTheLargestTextSize() throws {
        let app = launch([
            "-resetState", "-sampleData", "-stressPlaces", "20", "-sampleTrip",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ])
        try auditTheRest(app, size: "ax5")
    }

    /// With keepsakes in it (#74): the Journal, a thing's page and an entry's details, a drawer's
    /// riffle and spread, the Atlas's globe, map and Through time, Settings, Trips and Look back.
    @MainActor
    private func auditTheRest(_ app: XCUIApplication, size: String) throws {
        XCTAssertTrue(app.buttons["quickLogButton"].waitForExistence(timeout: 10))
        try audit(app, screen: "journal-filled", size: size)
        let entry = app.descendants(matching: .any)["journalEntry"].firstMatch
        bringIntoView(entry, in: app)
        // At the largest sizes a keepsake can sit half under the savour pill: tap again if the
        // first lands on the pill's edge.
        let page = app.descendants(matching: .any)["itemDetail"]
        for _ in 0 ..< 3 where !page.exists {
            entry.tap()
            _ = page.waitForExistence(timeout: 4)
        }
        XCTAssertTrue(page.exists, "The keepsake's page didn't open")
        try audit(app, screen: "item", size: size)
        let visit = app.descendants(matching: .any)["itemEntry"].firstMatch
        scrollUntilVisible(visit, in: app)
        visit.tap()
        XCTAssertTrue(app.buttons["entryDetailsDone"].waitForExistence(timeout: 10))
        try audit(app, screen: "entry-details", size: size)
        app.buttons["entryDetailsDone"].tap()
        app.navigationBars.buttons.firstMatch.tap()

        let trips = app.buttons["tripsButton"]
        XCTAssertTrue(trips.waitForExistence(timeout: 10))
        trips.tap()
        XCTAssertTrue(app.navigationBars["Trips"].waitForExistence(timeout: 10))
        try audit(app, screen: "trips", size: size)
        app.navigationBars["Trips"].buttons.firstMatch.tap()

        openSettings(app)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        try audit(app, screen: "settings", size: size)
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout: 10))

        app.tabBars.buttons["Collections"].tap()
        XCTAssertTrue(app.navigationBars["Collections"].waitForExistence(timeout: 10))
        if size == "default" {
            openDrawer(app, "Cafés")
            try audit(app, screen: "riffle", size: size)
            app.buttons["drawerSpread"].tap()
            try audit(app, screen: "spread", size: size)
            app.navigationBars["Cafés"].buttons.firstMatch.tap()
        }
        openLookBack(app)
        XCTAssertTrue(app.descendants(matching: .any)["statsScreen"].waitForExistence(timeout: 10))
        try audit(app, screen: "look-back", size: size)
        app.navigationBars.buttons.firstMatch.tap()
        try auditTheAtlas(app, size: size)
    }

    /// The Atlas's globe, Through time playing, and the unrolled map.
    @MainActor
    private func auditTheAtlas(_ app: XCUIApplication, size: String) throws {
        app.tabBars.buttons["Atlas"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["atlasGlobe"].waitForExistence(timeout: 10))
        try audit(app, screen: "atlas-globe", size: size)
        app.buttons["atlasTimelineButton"].tap()
        XCTAssertTrue(app.sliders["atlasTimelineSlider"].waitForExistence(timeout: 5))
        app.buttons["atlasTimelinePlay"].tap()
        try audit(app, screen: "through-time", size: size)
        app.buttons["atlasTimelineClose"].tap()
        app.buttons["atlasUnroll"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["atlasGlobe"].waitForNonExistence(timeout: 10))
        sleep(2)
        try audit(app, screen: "atlas-map", size: size)
    }

    /// The Journal, the cabinet, the Countries drawer with its globe, and quick-log's blanks,
    /// each audited and screenshotted.
    @MainActor
    private func auditMainScreens(_ app: XCUIApplication, size: String) throws {
        XCTAssertTrue(app.buttons["quickLogButton"].waitForExistence(timeout: 10))
        try audit(app, screen: "journal", size: size)

        // At accessibility sizes (AX3 up) the chest of drawers is shown instead of the cabinet.
        let listed = size == "ax5"
        if listed {
            app.tabBars.buttons["Collections"].tap()
            XCTAssertTrue(app.navigationBars["Collections"].waitForExistence(timeout: 10))
            XCTAssertTrue(labelled("Cafés", in: app).waitForExistence(timeout: 10))
        } else {
            openCollectionsAndWait(app)
        }
        try audit(app, screen: "cabinet", size: size)

        // `openDrawer` leaves the chest for the cabinet first.
        openDrawer(app, "Countries")
        XCTAssertTrue(app.descendants(matching: .any)["inkGlobe"].waitForExistence(timeout: 10))
        try audit(app, screen: "countries", size: size)
        app.navigationBars["Countries"].buttons.firstMatch.tap()

        let pill = app.buttons["quickLogButton"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        pill.tap()
        XCTAssertTrue(app.navigationBars["What did you savour?"].waitForExistence(timeout: 10))
        try audit(app, screen: "quick-log", size: size)
    }

    @MainActor
    private func audit(_ app: XCUIApplication, screen: String, size: String) throws {
        // Let a pushed screen's navigation bar and a search field finish moving; the audit reads
        // frames mid-animation otherwise.
        Thread.sleep(forTimeInterval: 1)
        attachScreenshot(of: app, named: "a11y-\(screen)-\(size)")
        // Each issue is reported with what it found and where, so a Nightly log says which element
        // to fix (the bare "Text clipped" says neither). Reporting it here still fails the test.
        try app.performAccessibilityAudit(for: audits(at: size)) { issue in
            let element = issue.element
            // UIKit's own search field (from `.searchable`) is always reported as possibly clipped
            // on iOS 27, at full height and at every text size; the app can't change how it draws.
            // Only that one pairing is let through; everything else still fails the test.
            if issue.auditType == .textClipped, element?.elementType == .searchField {
                return true
            }
            // Two more of the system's own, which the app can't change: a navigation bar's buttons
            // stop growing at a size iOS chooses, and Apple Maps' "Legal" link is its attribution.
            if issue.auditType == .dynamicType, let id = element?.identifier, !id.isEmpty,
               app.navigationBars.buttons[id].exists
            {
                return true
            }
            if issue.auditType == .hitRegion, element?.elementType == .link, element?.label == "Legal" {
                return true
            }
            // `AUDIT_COLLECT=1` (TEST_RUNNER_AUDIT_COLLECT for xcodebuild) lists every issue
            // without failing, to see them all in one run.
            if ProcessInfo.processInfo.environment["AUDIT_COLLECT"] != nil {
                let type = element.map { String(describing: $0.elementType) } ?? "?"
                print("AUDIT-ISSUE \(screen) \(size): \(issue.compactDescription) | \(element?.label ?? "?") | \(type)")
                return true
            }
            XCTFail(
                """
                \(screen) at \(size): \(issue.compactDescription) — \(issue.detailedDescription) \
                [element: "\(element?.label ?? "?")" id "\(element?.identifier ?? "?")" \
                type \(element.map { String(describing: $0.elementType) } ?? "?") \
                frame \(element.map { String(describing: $0.frame) } ?? "?")]
                """,
            )
            return true
        }
    }
}
