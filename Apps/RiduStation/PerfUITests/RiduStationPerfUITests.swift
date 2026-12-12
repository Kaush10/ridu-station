import XCTest

nonisolated final class RiduStationPerfUITests: XCTestCase {
    @MainActor func testTodayScroll() throws {
        let app = launchToday()
        let scroll = app.scrollViews["today.scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5), app.debugDescription)
        let pass = scroll.descendants(matching: .any)["today.interKnotPass"]
        XCTAssertTrue(pass.waitForExistence(timeout: 5), app.debugDescription)
        let baseline = try XCTUnwrap(scroll.value as? String, "Today scroll did not expose its offset")
        let baselineOffset = try XCTUnwrap(Int(baseline), "Invalid Today scroll offset: \(baseline)")
        // Start below the drawer in the page gutter, outside the Pass's drag area.
        let returnStart = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.25))
        let returnEnd = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.94))

        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric, XCTHitchMetric(application: app)]) {
            XCTAssertTrue(pass.isHittable, "The upward swipe must start on the pass tab")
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

    /// Flings the whole page to its foot and back, so every section leaves the viewport and returns.
    @MainActor func testTodayFullPageScroll() throws {
        let app = launchToday()
        let scroll = app.scrollViews["today.scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(scroll.descendants(matching: .any)["today.interKnotPass"].waitForExistence(timeout: 5))
        let top = try XCTUnwrap(scroll.value as? String, "Today scroll did not expose its offset")
        let upper = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.25))
        let lower = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.9))

        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric, XCTHitchMetric(application: app)]) {
            for _ in 0..<3 { lower.press(forDuration: 0.01, thenDragTo: upper, withVelocity: .fast, thenHoldForDuration: 0) }
            XCTAssertNotEqual(scroll.value as? String, top, "Flinging up did not move the Today scroll view")
            for _ in 0..<3 { upper.press(forDuration: 0.01, thenDragTo: lower, withVelocity: .fast, thenHoldForDuration: 0) }
            let returned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", top), object: scroll)
            XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 5), .completed,
                           "Today scroll did not return to \(top). Current offset \(scroll.value ?? "missing")")
        }
    }

    @MainActor func testPassTabTugAndTapsSwitchTheDeck() {
        let app = launchToday()
        let scroll = app.scrollViews["today.scroll"]
        let pass = scroll.descendants(matching: .any)["today.interKnotPass"]
        let battery = scroll.descendants(matching: .any)["today.batteryTab"]
        // The Stats toggle draws only in pass mode. Both tabs stay in the tree, one tucked behind the deck.
        let stats = scroll.buttons["Stats"]
        XCTAssertTrue(pass.waitForExistence(timeout: 5), app.debugDescription)
        func waitForPassMode(_ shown: Bool, _ message: String) {
            let reached = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == %@", NSNumber(value: shown)),
                                                    object: stats)
            XCTAssertEqual(XCTWaiter.wait(for: [reached], timeout: 5), .completed, "\(message)\n\(app.debugDescription)")
        }
        waitForPassMode(false, "The deck did not open in battery mode")

        let pull = pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        pull.press(forDuration: 0.01, thenDragTo: pull.withOffset(CGVector(dx: 0, dy: 120)),
                   withVelocity: .default, thenHoldForDuration: 0)
        waitForPassMode(true, "Tugging the pass tab did not open pass mode")

        let calendar = scroll.buttons["Calendar"]
        calendar.tap()
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: calendar)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 5), .completed,
                       "The Calendar toggle did not take the tap\n\(app.debugDescription)")

        battery.tap()
        waitForPassMode(false, "Tapping the battery tab did not return to battery mode")

        pass.tap()
        waitForPassMode(true, "Tapping the pass tab did not open pass mode")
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

nonisolated final class DrawerInteractionTests: XCTestCase {
    @MainActor private lazy var app = XCUIApplication()

    @MainActor func testStageBuffsDismissFromCard() {
        open("codex", route: "codex?sheet=buffs")
        interruptThenDismiss(text("United Strength"))
    }

    @MainActor func testCappedBuffsScrollAndDismiss() {
        open("codex", route: "codex?sheet=buffs", board: "07.7")
        let title = text("Stage buffs")
        scrollAndReturn(title)
        dismiss(text("United Strength"))
    }

    @MainActor func testSettingsScrollAndDismiss() {
        open("settings")
        let title = text("Settings")
        scrollAndReturn(title)
        let rest = title.frame.minY
        drag(from: rest + 180, by: 140, speed: .fast, hold: 0.4)
        XCTAssertEqual(title.frame.minY, rest, accuracy: 3)
        dismiss(title)
    }

    @MainActor func testAccountDismissFromSources() {
        open("account", route: "today?sheet=account")
        interruptThenDismiss(text("Enka showcase"))
    }

    @MainActor func testColdAccountDismissFromContent() {
        open("account-cold-start")
        interruptThenDismiss(text("LINK YOUR PROXY"))
    }

    @MainActor func testEngineExpandsCollapsesAndDismisses() {
        open("codex", route: "codex?sheet=wEngine&id=14137&name=Qingming+Birdcage", board: "06.7")
        let title = text("W-ENGINE")
        let half = title.frame.minY
        drag(from: half + 40, by: -310, speed: .fast)
        XCTAssertLessThan(title.frame.minY, half - 180)
        drag(from: title.frame.minY + 70, by: 280, speed: .slow)
        XCTAssertEqual(title.frame.minY, half, accuracy: 12)
        interruptThenDismiss(title)
    }

    /// 04.6: the ground stays glass at the half and through every drag. It turns solid once the sheet lands on full,
    /// and a pull down from full turns it glass again before the release.
    @MainActor func testBuildGroundIsSolidOnlyAtRestOnFull() {
        open("agents", route: Self.build, extra: ["-StationDrawerTrace"])
        let trace = drawerTrace()
        var log = waitFor("land.half", in: trace)
        let half = trace.frame.minY

        drag(from: half + 150, by: -120, speed: .slow, hold: 0.4)
        XCTAssertEqual(trace.frame.minY, half, accuracy: 3, "An interrupted pull did not settle back on the half")
        XCTAssertFalse(events(trace).contains("ground.solid"), "An interrupted pull turned the ground solid")

        drag(from: half + 150, by: -340, speed: .slow)
        log = waitFor("ground.solid", in: trace)
        XCTAssertLessThan(log.lastIndex(of: "land.large") ?? .max, log.lastIndex(of: "ground.solid") ?? -1,
                          "The ground turned solid before the sheet landed on full: \(log)")
        RunLoop.current.run(until: Date.now.addingTimeInterval(1))
        log = events(trace)
        XCTAssertEqual(log.last { $0.hasPrefix("ground.") }, "ground.solid", "The ground left full before a pull: \(log)")
        let top = trace.frame.minY

        var mark = log.count
        drag(from: top + 110, by: 120, speed: .slow, hold: 0.4)
        log = waitFor("ground.solid", in: trace, after: mark)
        let held = Array(log[mark...])
        XCTAssertEqual(held.first, "ground.glass", "A pull down from full kept the solid ground: \(held)")
        XCTAssertFalse(held.contains("select.half"), "An interrupted pull down left full: \(held)")
        XCTAssertEqual(trace.frame.minY, top, accuracy: 3, "An interrupted pull down did not spring back to full")

        mark = log.count
        drag(from: top + 110, by: 340, speed: .slow)
        log = waitFor("land.half", in: trace, after: mark)
        let pulled = Array(log[mark...])
        XCTAssertLessThan(pulled.firstIndex(of: "ground.glass") ?? .max, pulled.firstIndex(of: "select.half") ?? -1,
                          "The ground stayed solid after the pull left full: \(pulled)")
        XCTAssertFalse(pulled.contains("ground.solid"), "The ground turned solid on the way to the half: \(pulled)")
        XCTAssertEqual(trace.frame.minY, half, accuracy: 3)
    }

    /// 07.2, 01b.3b S1: a drawer lands solid on full however it is raised. A content pan carries the sheet to full and
    /// scrolls on, so the selection arrives after the sheet has stopped. A grabber drag raises the sheet alone. Each
    /// lands on full before the ground turns solid, an interrupted pull stays glass, and a pull back down lands on the
    /// half on glass. Build (04.6) and Boss (06) are the controls.
    @MainActor func testFullDrawerLandsSolidFromAContentPanOrTheGrabber() {
        let cases = [(Self.disc, "content"), (Self.disc, "grabber"), (Self.build, "content"), (Self.boss, "content")]
        for (route, input) in cases {
            let name = "\(route) by \(input)"
            open("agents", route: route, extra: ["-StationDrawerTrace"])
            let trace = drawerTrace()
            var log = waitFor("land.half", in: trace)
            let half = trace.frame.minY

            drag(from: half + 220, by: -90, speed: .slow, hold: 0.4)
            XCTAssertEqual(trace.frame.minY, half, accuracy: 3, "\(name): an interrupted pull did not settle back")
            XCTAssertFalse(events(trace).contains("ground.solid"), "\(name): an interrupted pull turned solid")

            var mark = events(trace).count
            if input == "content" {
                drag(from: half + 220, by: -(half + 160), speed: .slow, hold: 0.3)
            } else {
                drag(from: half + 5, by: -(half - 30), speed: .slow)
            }
            log = waitFor("ground.solid", in: trace, after: mark)
            let raised = Array(log[mark...])
            XCTAssertLessThan(raised.lastIndex(of: "land.large") ?? .max, raised.lastIndex(of: "ground.solid") ?? -1,
                              "\(name): the ground turned solid before the sheet landed on full: \(raised)")
            RunLoop.current.run(until: Date.now.addingTimeInterval(1))
            XCTAssertEqual(events(trace).last { $0.hasPrefix("ground.") }, "ground.solid", "\(name): \(events(trace))")
            let top = trace.frame.minY

            mark = events(trace).count
            drag(from: top + 5, by: half - top + 40, speed: .slow)
            log = waitFor("land.half", in: trace, after: mark)
            let lowered = Array(log[mark...])
            XCTAssertFalse(lowered.contains("ground.solid"), "\(name): the ground turned solid on the way down: \(lowered)")
            XCTAssertEqual(lowered.last { $0.hasPrefix("ground.") }, "ground.glass", "\(name): \(lowered)")
            XCTAssertEqual(trace.frame.minY, half, accuracy: 3, "\(name): the pull down did not land on the half")
        }
    }

    /// A drawer that opens straight at full is solid from its first frame.
    @MainActor func testFullBuildOpensSolid() {
        open("agents", route: Self.build, extra: ["-StationDrawerTrace", "-AgentDrawerBoard", "04.6"])
        let trace = drawerTrace()
        let log = waitFor("land.large", in: trace)
        XCTAssertEqual(log.first(where: { $0.hasPrefix("ground.") }), "ground.solid", "\(log)")
        XCTAssertFalse(log.contains("ground.glass"), "A full launch showed glass: \(log)")
    }

    /// 03.3, 08.13: the drawer opens at its top, and the Compare row takes a tap anywhere it is drawn, down to the
    /// lip's own row, at rest (where the drawer's foot cuts it) and scrolled. Each tap lands with the head compact.
    @MainActor func testCompareRowTakesTapsDownToTheLip() {
        let (fixture, title, target) = ("agents", "Compare starred", app.staticTexts["STATS"])
        for scrolled in [false, true] {
            for spot in [0.1, 0.5, 1.0] {
                open(fixture, route: "agents?detent=expanded")
                let lip = head("Expanded")
                // A page band restored on launch used to send the drawer to its end about a second in.
                RunLoop.current.run(until: Date.now.addingTimeInterval(1.5))
                let grades = app.staticTexts["BUILD GRADES"].firstMatch
                XCTAssertGreaterThanOrEqual(grades.frame.minY, app.buttons["publicHead.drum"].firstMatch.frame.maxY,
                                            "The drawer opened scrolled away from its top")
                if scrolled { drag(from: 400, by: -90, speed: .slow, hold: 0.4) }
                let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
                XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
                // The lip draws a 28-pt row and reaches 8 pt below it; everything above that row is the window's.
                let bottom = min(row.frame.maxY, lip.frame.maxY - 36)
                let y = row.frame.minY + 2 + (bottom - row.frame.minY - 4) * spot
                app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: row.frame.midX, dy: y)).tap()
                XCTAssertTrue(target.wait(for: \.exists, toEqual: true, timeout: 5),
                              "\(fixture) \(scrolled ? "scrolled" : "at rest"): a tap at y \(y) missed \(title)")
                XCTAssertTrue(head("Compact").exists)
            }
        }
    }

    /// 08.14 a179K: with nothing starred there is no Compare row, and the next Go to row takes its place under the
    /// header with the same spacing.
    @MainActor func testNoStarredLeavesNoCompareRow() {
        func firstRowGap(_ fixture: String, first: String) -> CGFloat {
            open(fixture, route: "agents?detent=expanded")
            _ = head("Expanded")
            let header = app.staticTexts["GO TO"].firstMatch
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", first)).firstMatch
            XCTAssertTrue(header.waitForExistence(timeout: 5) && row.waitForExistence(timeout: 5), app.debugDescription)
            return row.frame.minY - header.frame.maxY
        }
        let starred = firstRowGap("agents", first: "Compare starred")
        let none = firstRowGap("agents-empty-starred", first: "Bangboos")
        for title in ["Compare starred", "Star up to"] {
            XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch.exists,
                           "\(title) shows with nothing starred")
        }
        XCTAssertEqual(none, starred, accuracy: 0.5, "The first Go to row left a gap where Compare was")
    }

    /// The lip keeps its drag and its tap, and a tap below the open drawer, over the dimmed search field and the page,
    /// closes it without opening what is under it.
    @MainActor func testOpenTopDrawerKeepsItsHandleAndScrim() {
        open("agents", route: "agents?detent=expanded")
        var lip = head("Expanded")
        drag(from: lip.frame.midY, by: 150 - lip.frame.midY, speed: .fast)
        _ = head("Compact")

        open("agents", route: "agents?detent=expanded")
        lip = head("Expanded")
        lip.tap()
        _ = head("Compact")

        open("agents", route: "agents?detent=expanded", extra: ["-StationDrawerTrace"])
        lip = head("Expanded")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: lip.frame.maxY + 24)).tap()
        _ = head("Compact")
        XCTAssertFalse(app.descendants(matching: .any)["stationDrawer.trace"].waitForExistence(timeout: 1.5),
                       "A tap on the scrim reached the page and opened a sheet")
    }

    @MainActor private func head(_ detent: String) -> XCUIElement {
        // The lip's value is "<Detent>, <lamp>"; the bar's drum carries the bare detent.
        let lip = app.buttons.matching(NSPredicate(format: "label == %@ AND value BEGINSWITH %@", "Agents", detent + ",")).firstMatch
        XCTAssertTrue(lip.waitForExistence(timeout: 8), "The Agents head never reached \(detent): \(app.debugDescription)")
        return lip
    }

    private static let build = "agents?sheet=build&agent=1371"
    private static let disc = "codex?sheet=driveDisc&name=Yunkui+Tales"
    private static let boss = "codex?sheet=boss&boss=Dead+End+Butcher"

    @MainActor private func drawerTrace() -> XCUIElement {
        let trace = app.descendants(matching: .any)["stationDrawer.trace"]
        XCTAssertTrue(trace.waitForExistence(timeout: 15), app.debugDescription)
        return trace
    }

    @MainActor private func events(_ trace: XCUIElement) -> [String] {
        (trace.value as? String ?? "").split(separator: " ").map { String($0.prefix { $0 != "@" }) }
    }

    @MainActor @discardableResult
    private func waitFor(_ event: String, in trace: XCUIElement, after count: Int = 0) -> [String] {
        let deadline = Date.now.addingTimeInterval(6)
        while Date.now < deadline {
            let log = events(trace)
            if log.count > count, log[count...].contains(event) { return log }
            RunLoop.current.run(until: Date.now.addingTimeInterval(0.1))
        }
        XCTFail("\(event) never arrived: \(trace.value ?? "no trace")")
        return events(trace)
    }

    @MainActor private func open(_ fixture: String, route: String? = nil, board: String? = nil, extra: [String] = []) {
        continueAfterFailure = false
        if app.state != .notRunning { app.terminate() }
        app.launchArguments = ["-PublicFixture", fixture, "-PublicFixtureRemoteArt", "0", "-StationPerfHUD", "0"]
        if let route { app.launchArguments += ["-PublicRoute", route] }
        if let board { app.launchArguments += ["-CodexDrawerBoard", board] }
        app.launchArguments += extra
        app.launch()
    }

    @MainActor private func text(_ label: String) -> XCUIElement {
        let element = app.staticTexts.matching(NSPredicate(format: "label == %@", label)).firstMatch
        XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 15), app.debugDescription)
        return element
    }

    @MainActor private func scrollAndReturn(_ title: XCUIElement) {
        let top = title.frame.minY
        drag(from: top + 210, by: -120, speed: .slow, hold: 0.3)
        XCTAssertLessThan(title.frame.minY, top - 35)
        drag(from: top + 140, by: 165, speed: .slow, hold: 0.3)
        XCTAssertEqual(title.frame.minY, top, accuracy: 3)
    }

    @MainActor private func interruptThenDismiss(_ marker: XCUIElement) {
        let rest = marker.frame.minY
        drag(from: min(marker.frame.midY, app.frame.height - 100), by: 42, speed: .slow, hold: 0.3)
        XCTAssertEqual(marker.frame.minY, rest, accuracy: 3)
        dismiss(marker)
    }

    @MainActor private func dismiss(_ marker: XCUIElement) {
        let start = min(marker.frame.midY + 80, app.frame.height - 210)
        drag(from: start, by: 175, speed: .fast)
        XCTAssertTrue(marker.waitForNonExistence(timeout: 3), "Content swipe left the sheet open")
        XCTAssertTrue(app.buttons["sidebar.open"].wait(for: \.isHittable, toEqual: true, timeout: 4))
    }

    @MainActor private func drag(from y: CGFloat, by distance: CGFloat, speed: XCUIGestureVelocity, hold: TimeInterval = 0) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.43, dy: y / app.frame.height))
        start.press(forDuration: 0.04, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)),
                    withVelocity: speed, thenHoldForDuration: hold)
    }
}
