import XCTest

nonisolated final class RiduStationPerfUITests: XCTestCase {
    @MainActor func testTodayScroll() throws {
        let app = launchToday()
        let scroll = app.scrollViews["today.scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5), app.debugDescription)
        let pass = scroll.descendants(matching: .any)["today.interKnotPass"]
        XCTAssertTrue(pass.waitForExistence(timeout: 5), app.debugDescription)
        let claimed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "Claimed today"),
                                                object: pass)
        XCTAssertEqual(XCTWaiter.wait(for: [claimed], timeout: 5), .completed, app.debugDescription)
        let baseline = try XCTUnwrap(scroll.value as? String, "Today scroll did not expose its offset")
        let baselineOffset = try XCTUnwrap(Int(baseline), "Invalid Today scroll offset: \(baseline)")
        // Start below the drawer in the page gutter, outside the Pass's drag area.
        let returnStart = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.25))
        let returnEnd = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.94))

        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric, XCTHitchMetric(application: app)]) {
            XCTAssertTrue(pass.isHittable, "The upward swipe must start on the collapsed pass")
            let start = pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = start.withOffset(CGVector(dx: 0, dy: -320))
            start.press(forDuration: 0.01, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
            guard let value = scroll.value as? String, let offset = Int(value) else {
                XCTFail("Today scroll offset was missing after swipe up")
                return
            }
            XCTAssertGreaterThan(offset, baselineOffset, "Swipe up did not move the main Today scroll view")
            returnStart.press(forDuration: 0.01, thenDragTo: returnEnd, withVelocity: .fast, thenHoldForDuration: 0)
            let returned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", baseline),
                                                     object: scroll)
            XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 5), .completed,
                           "Today scroll did not return from \(offset) to \(baseline). Current offset \(scroll.value ?? "missing")")
        }
    }

    @MainActor func testPassPullOpensTucksAndTapOpens() {
        let app = launchToday()
        let pass = app.scrollViews["today.scroll"].descendants(matching: .any)["today.interKnotPass"]
        XCTAssertTrue(pass.waitForExistence(timeout: 5), app.debugDescription)
        let expanded = NSPredicate(format: "value CONTAINS %@", ", expanded")
        let peek = NSPredicate(format: "value != nil AND NOT (value CONTAINS %@)", ", expanded")
        func waitFor(_ state: NSPredicate, _ message: String) {
            let reached = XCTNSPredicateExpectation(predicate: state, object: pass)
            XCTAssertEqual(XCTWaiter.wait(for: [reached], timeout: 5), .completed, "\(message)\n\(app.debugDescription)")
        }
        waitFor(peek, "The pass did not start collapsed")
        let peekHeight = pass.frame.height

        let pull = pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        pull.press(forDuration: 0.01, thenDragTo: pull.withOffset(CGVector(dx: 0, dy: 200)),
                   withVelocity: .default, thenHoldForDuration: 0)
        waitFor(expanded, "Pulling down did not open the pass")
        XCTAssertGreaterThan(pass.frame.height, peekHeight + 160, "The opened pass did not grow")

        // The tuck gesture lives on the printed card at the top of the expanded pass.
        let tuck = pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 200))
        tuck.press(forDuration: 0.01, thenDragTo: tuck.withOffset(CGVector(dx: 0, dy: -180)),
                   withVelocity: .default, thenHoldForDuration: 0)
        waitFor(peek, "Pushing up did not tuck the pass")

        pass.tap()
        waitFor(expanded, "Tapping the collapsed pass did not open it")
    }

    @MainActor func testTopDrawerOpenAndClose() {
        let app = launchToday()
        let drawer = app.descendants(matching: .any)["publicHead.drum"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 5), app.debugDescription)

        measure(metrics: [XCTHitchMetric(application: app)]) {
            drawer.tap()
            let expanded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Expanded"),
                                                      object: drawer)
            XCTAssertEqual(XCTWaiter.wait(for: [expanded], timeout: 5), .completed, app.debugDescription)
            drawer.tap()
            let compact = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != nil AND value != %@", "Expanded"),
                                                     object: drawer)
            XCTAssertEqual(XCTWaiter.wait(for: [compact], timeout: 5), .completed, app.debugDescription)
        }
    }

    @MainActor func testSidebarDragAndClose() {
        let app = launchToday()
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.45))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.45))
        let close = app.buttons["sidebar.close"]
        let closePoint = app.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.45))
        let menu = app.buttons["sidebar.open"]

        measure(metrics: [
            XCTHitchMetric(application: app),
            XCTOSSignpostMetric(subsystem: "com.kaush.ridustation", category: "PointsOfInterest", name: "Sidebar.drag"),
            XCTOSSignpostMetric(subsystem: "com.kaush.ridustation", category: "PointsOfInterest", name: "StationShell.settle")
        ]) {
            start.press(forDuration: 0.04, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            XCTAssertTrue(close.wait(for: \.isEnabled, toEqual: true, timeout: 5))
            closePoint.tap()
            XCTAssertTrue(menu.waitForExistence(timeout: 5))
        }
    }

    @MainActor private func launchToday() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-PublicFixture", "today", "-PublicFixtureRemoteArt", "0",
                               "-StationPerf", "1", "-StationPerfHUD", "0"]
        app.launch()
        XCTAssertTrue(app.buttons["sidebar.open"].waitForExistence(timeout: 10))
        return app
    }
}
