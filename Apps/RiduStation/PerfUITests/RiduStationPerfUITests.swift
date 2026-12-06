import XCTest

nonisolated final class RiduStationPerfUITests: XCTestCase {
    @MainActor func testTodayScroll() {
        let app = launchToday()
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))

        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric, XCTHitchMetric(application: app)]) {
            scroll.swipeUp(velocity: .fast)
            scroll.swipeDown(velocity: .fast)
        }
    }

    @MainActor func testTopDrawerOpenAndClose() {
        let app = launchToday()
        let drawer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND value != nil", "Today")).firstMatch
        XCTAssertTrue(drawer.waitForExistence(timeout: 5))

        measure(metrics: [XCTHitchMetric(application: app)]) {
            drawer.tap()
            let expanded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Expanded"),
                                                      object: drawer)
            XCTAssertEqual(XCTWaiter.wait(for: [expanded], timeout: 5), .completed)
            drawer.tap()
            let compact = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", "Expanded"),
                                                     object: drawer)
            XCTAssertEqual(XCTWaiter.wait(for: [compact], timeout: 5), .completed)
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
