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

        measure(metrics: [RequiredMetric("Today scroll signpost", XCTOSSignpostMetric.scrollingAndDecelerationMetric),
                          RequiredMetric("Today scroll hitches", XCTHitchMetric(application: app))]) {
            scroll.swipeUp(velocity: .fast)
            guard let value = scroll.value as? String, let offset = Int(value) else {
                XCTFail("Today scroll offset was missing after swipe up")
                return
            }
            XCTAssertGreaterThan(offset, baselineOffset, "Swipe up did not move the main Today scroll view")
            scroll.swipeDown(velocity: .fast)
            let returned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", baseline),
                                                     object: scroll)
            XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 5), .completed, "Today scroll did not return to its start")
        }
    }

    @MainActor func testTopDrawerOpenAndClose() {
        let app = launchToday()
        let drawer = app.otherElements["publicHead.drum"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 5), app.debugDescription)

        measure(metrics: [RequiredMetric("Top Drawer hitches", XCTHitchMetric(application: app))]) {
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
            RequiredMetric("Sidebar hitches", XCTHitchMetric(application: app)),
            RequiredMetric("Sidebar drag", XCTOSSignpostMetric(subsystem: "com.kaush.ridustation", category: "PointsOfInterest", name: "Sidebar.drag")),
            RequiredMetric("Sidebar settle", XCTOSSignpostMetric(subsystem: "com.kaush.ridustation", category: "PointsOfInterest", name: "StationShell.settle"))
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

private nonisolated final class RequiredMetric: NSObject, XCTMetric {
    private let name: String
    private let metric: any XCTMetric

    init(_ name: String, _ metric: any XCTMetric) {
        self.name = name
        self.metric = metric
    }

    func copy(with zone: NSZone? = nil) -> Any {
        RequiredMetric(name, metric.copy(with: zone) as! any XCTMetric)
    }

    func willBeginMeasuring() { metric.willBeginMeasuring?() }

    func didStopMeasuring() { metric.didStopMeasuring?() }

    func reportMeasurements(from startTime: XCTPerformanceMeasurementTimestamp,
                            to endTime: XCTPerformanceMeasurementTimestamp) throws -> [XCTPerformanceMeasurement] {
        let measurements = try metric.reportMeasurements(from: startTime, to: endTime)
        XCTAssertFalse(measurements.isEmpty, "\(name) captured no samples")
        XCTAssertTrue(measurements.allSatisfy { $0.doubleValue.isFinite }, "\(name) captured a non-finite sample")
        return measurements
    }
}
