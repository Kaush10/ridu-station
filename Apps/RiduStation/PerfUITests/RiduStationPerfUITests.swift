import XCTest

nonisolated final class RiduStationPerfUITests: XCTestCase {
    @MainActor func testCheckInPreviewAndClaimKeepTheSpinesInPlace() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-PublicFixture", "today-check-in", "-PublicFixtureRemoteArt", "0"]
        app.launch()
        let claim = app.buttons["today.checkIn.claim"]
        XCTAssertTrue(claim.waitForExistence(timeout: 15))
        if !claim.isHittable { app.swipeUp() }
        let today = app.buttons["Day 4, today"]
        let dayFive = app.buttons["Day 5"]
        XCTAssertTrue(today.isSelected)
        let original = today.frame
        let fifth = dayFive.frame
        dayFive.tap()
        XCTAssertTrue(app.staticTexts["today.checkIn.upcoming"].waitForExistence(timeout: 3))
        XCTAssertTrue(dayFive.isSelected)
        XCTAssertEqual(dayFive.frame.midY, fifth.midY, accuracy: 0.5)
        XCTAssertFalse(claim.exists)
        let collected = app.buttons["Day 2"]
        collected.tap()
        XCTAssertTrue(app.descendants(matching: .any)["today.checkIn.received"].waitForExistence(timeout: 3))
        XCTAssertTrue(collected.isSelected)
        XCTAssertFalse(claim.exists)
        XCTAssertFalse(app.buttons["today.checkIn.return"].exists)
        today.tap()
        XCTAssertTrue(claim.waitForExistence(timeout: 3))
        claim.tap()
        XCTAssertTrue(app.descendants(matching: .any)["today.checkIn.received"].waitForExistence(timeout: 5))
        XCTAssertFalse(claim.exists)
        XCTAssertTrue(today.isSelected)
        XCTAssertEqual(today.frame.midX, original.midX, accuracy: 1)
        XCTAssertEqual(today.frame.midY, original.midY, accuracy: 1)
    }

    @MainActor func testTodayScroll() throws {
        let app = launchToday()
        let scroll = app.scrollViews["today.scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5), app.debugDescription)
        let pass = scroll.descendants(matching: .any)["today.interKnotPass"]
        XCTAssertTrue(pass.waitForExistence(timeout: 5), app.debugDescription)
        let baseline = try XCTUnwrap(scroll.value as? String, "Today scroll did not expose its offset")
        let baselineOffset = try XCTUnwrap(Int(baseline), "Invalid Today scroll offset: \(baseline)")
        // Start below the drawer and clear of the system edge gestures on larger phones.
        let returnStart = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.32))
        let returnEnd = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.90))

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
        // This tests the tab and well, not the modal ticket that can cover a claimed pass.
        let app = launchToday(extra: ["-PublicRoute", "today", "-TodayClaimCeremonyReplays", "0",
                                      "-TodayClaimCeremonyOnce", "0"], fixture: "today-pass-waiting")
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

        let total = scroll.buttons["Total Collected"]
        XCTAssertTrue(total.wait(for: \.isHittable, toEqual: true, timeout: 5))
        total.tap()
        let since = scroll.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Since '")).firstMatch
        XCTAssertTrue(since.waitForExistence(timeout: 5))

        let calendar = scroll.buttons["Calendar"]
        // A regular XCUI tap can auto-scroll the already visible well on a scaled deck.
        // Tap the actual center and require the selection to change without moving Today.
        let before = scroll.value as? String
        XCTAssertTrue(calendar.waitForExistence(timeout: 5))
        calendar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: calendar)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 5), .completed,
                       "The Calendar toggle did not take the tap\n\(app.debugDescription)")

        XCTAssertEqual(scroll.value as? String, before)
        battery.tap()
        waitForPassMode(false, "Tapping the battery tab did not return to battery mode")

        pass.tap()
        waitForPassMode(true, "Tapping the pass tab did not open pass mode")
        XCTAssertTrue(stats.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertTrue(total.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor func testCalendarIsAvailableAfterTheClaimLands() {
        let app = launchToday(extra: ["-TodayClaimCeremony", "1", "-TodayClaimCeremonyReplays", "0"])
        let scroll = app.scrollViews["today.scroll"]
        let pass = scroll.descendants(matching: .any)["today.interKnotPass"]
        XCTAssertTrue(pass.wait(for: \.isHittable, toEqual: true, timeout: 10))
        pass.tap()
        let ticket = app.descendants(matching: .any)["today.passClaim"]
        XCTAssertTrue(ticket.wait(for: \.isHittable, toEqual: true, timeout: 6))
        ticket.tap()
        XCTAssertTrue(ticket.waitForNonExistence(timeout: 6))
        let calendar = scroll.buttons["Calendar"]
        XCTAssertTrue(calendar.wait(for: \.isHittable, toEqual: true, timeout: 5))
        calendar.tap()
        XCTAssertTrue(calendar.wait(for: \.isSelected, toEqual: true, timeout: 5))
    }

    @MainActor func testClaimWaitsForTheBatteryDrawerToClose() {
        let app = launchToday(extra: ["-TodayClaimCeremony", "1", "-TodayClaimCeremonyReplays", "0",
                                      "-PublicRoute", "today?deck=pass&detent=medium"], fixture: "today-pass-stacked")
        let drawer = app.descendants(matching: .any)["publicHead.drum"]
        let expanded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Expanded"),
                                                  object: drawer)
        XCTAssertEqual(XCTWaiter.wait(for: [expanded], timeout: 6), .completed)
        let ticket = app.descendants(matching: .any)["today.passClaim"]
        XCTAssertFalse(ticket.waitForExistence(timeout: 2))
        drawer.tap()
        XCTAssertTrue(ticket.wait(for: \.isHittable, toEqual: true, timeout: 8))
        ticket.tap()
        XCTAssertTrue(ticket.waitForNonExistence(timeout: 6))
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

    @MainActor func testSidebarSwitchBetweenTodayAndCodex() {
        let app = launchToday()
        let menu = app.buttons["sidebar.open"]
        let today = app.scrollViews["today.scroll"]
        let codex = app.buttons["codex.category.bosses"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        measure(metrics: [
            XCTHitchMetric(application: app),
            XCTOSSignpostMetric(subsystem: "com.kaush.ridustation", category: "PointsOfInterest", name: "StationShell.settle")
        ]) {
            for (row, destination) in [("sidebar.codex", codex), ("sidebar.today", today)] {
                menu.tap()
                let button = app.buttons[row]
                XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 5))
                button.tap()
                XCTAssertTrue(destination.waitForExistence(timeout: 5))
                XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 5))
            }
        }
    }

    @MainActor private func launchToday(extra: [String] = [], fixture: String = "today") -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-PublicFixture", fixture, "-PublicFixtureRemoteArt", "0",
                               "-StationPerf", "1", "-StationPerfHUD", "0", "-SidebarStaticBackdrop", "1"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["sidebar.open"].waitForExistence(timeout: 10))
        return app
    }
}

nonisolated final class DrawerInteractionTests: XCTestCase {
    @MainActor private lazy var app = XCUIApplication()

    @MainActor func testPullsPushesDetailsOutsideDrawerAndReturnsToPlan() {
        open("pulls")
        let history = app.buttons["pulls.history"]
        let milestone = app.buttons["80% chance by 194 pulls"]
        XCTAssertTrue(milestone.wait(for: \.isHittable, toEqual: true, timeout: 15))
        milestone.tap()
        XCTAssertTrue(app.staticTexts["PREVIEW"].waitForExistence(timeout: 4))
        history.tap()
        let recent = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lycaon,'")).firstMatch
        XCTAssertTrue(recent.wait(for: \.isHittable, toEqual: true, timeout: 5))
        recent.tap()
        XCTAssertTrue(app.staticTexts["Later than most"].waitForExistence(timeout: 5))
        XCTAssertTrue(history.waitForNonExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Menu"].isHittable)
        app.navigationBars.buttons.firstMatch.tap()
        let log = app.buttons["Pull log, 548 pulls"]
        XCTAssertTrue(log.wait(for: \.isHittable, toEqual: true, timeout: 5))
        log.tap()
        let rank = app.buttons["A-rank, 52 pulls"]
        XCTAssertTrue(rank.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(history.waitForNonExistence(timeout: 4))
        rank.tap()
        XCTAssertTrue(app.staticTexts["7 of 548 pulls"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        let plan = app.buttons["pulls.plan"]
        XCTAssertTrue(plan.wait(for: \.isHittable, toEqual: true, timeout: 5))
        plan.tap()
        XCTAssertTrue(app.buttons["pulls.budget"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(app.staticTexts["AT BUDGET"].waitForExistence(timeout: 5))
    }

    @MainActor func testPullsStartsWithoutAnAgentAndCancelsBudget() {
        open("pulls-cold-start")
        let create = app.buttons["New plan"]
        XCTAssertTrue(create.wait(for: \.isHittable, toEqual: true, timeout: 10))
        create.tap()
        let start = app.buttons["Start plan"]
        XCTAssertTrue(start.wait(for: \.isHittable, toEqual: true, timeout: 5))
        start.tap()
        let budget = app.buttons["Set budget"]
        XCTAssertTrue(budget.wait(for: \.isHittable, toEqual: true, timeout: 5))
        budget.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.wait(for: \.isHittable, toEqual: true, timeout: 5))
        cancel.tap()
        XCTAssertTrue(budget.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor func testPullsArchivesAndRestoresActivePlan() {
        open("pulls")
        func tap(_ label: String) {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 8))
            button.tap()
        }
        tap("Manage plans")
        tap("Archive Plan")
        XCTAssertTrue(app.staticTexts["No other plan will be active."].waitForExistence(timeout: 5))
        tap("Archive Plan")
        tap("View archive")
        tap("Restore Default Plan")
        XCTAssertTrue(app.buttons["80% chance by 194 pulls"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["pulls.budget"].label.hasPrefix("84,"))
    }

    @MainActor func testReviewRemainingCodesKeepsTheEarnedRewardAvailable() {
        reviewRemainingCodes()
        app.buttons["Results"].tap()
        saveEarnedReward()
    }

    @MainActor func testRetryingTwoRejectedCodesKeepsTheFirstRewardAvailable() {
        reviewRemainingCodes()
        let redeem = app.buttons["Redeem 2 codes"]
        redeem.tap()
        XCTAssertTrue(redeem.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Add 100 to Plan"].waitForExistence(timeout: 12))
        for outcome in ["FINALITY34, Redeemed, 100 Polychromes", "NEWERIDU34, Already used", "PROXYNET34, Invalid code"] {
            let row = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", outcome)).firstMatch
            XCTAssertTrue(row.exists, outcome)
        }
        saveEarnedReward()
    }

    @MainActor private func reviewRemainingCodes() {
        open("events-codes-sealed", route: "events?sheet=codes&ceremony=interrupted")
        let review = app.buttons["Review remaining codes"]
        XCTAssertTrue(review.wait(for: \.isHittable, toEqual: true, timeout: 12))
        review.tap()
        XCTAssertTrue(app.buttons["Redeem 2 codes"].wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor private func saveEarnedReward() {
        let save = app.buttons["Add 100 to Plan"]
        XCTAssertTrue(save.wait(for: \.isHittable, toEqual: true, timeout: 12))
        save.tap()
        XCTAssertTrue(app.staticTexts["Added to Plan"].waitForExistence(timeout: 5))
        XCTAssertFalse(save.exists)
    }

    @MainActor func testReopeningImportAfterABadLinkOffersAFreshFileOrPaste() {
        open("pulls-import-bad-link")
        let error = text("Not a Signal Search link")
        XCTAssertTrue(app.buttons["Paste again"].exists)
        dismiss(error)
        let start = app.buttons["Import"]
        XCTAssertTrue(start.wait(for: \.isHittable, toEqual: true, timeout: 5))
        start.tap()
        XCTAssertTrue(app.buttons["Choose UIGF file"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(app.buttons["Paste Signal Search link"].exists)
        XCTAssertFalse(error.exists)
    }

    @MainActor func testPullsImportOffersSeparatePityReview() {
        open("pulls-import")
        let save = app.buttons["Save 64 pulls"]
        XCTAssertTrue(save.wait(for: \.isHittable, toEqual: true, timeout: 15))
        save.tap()
        let review = app.buttons["Review pity for Plan"]
        XCTAssertTrue(review.wait(for: \.isHittable, toEqual: true, timeout: 8))
        review.tap()
        let update = app.buttons["Update pity"]
        XCTAssertTrue(update.waitForExistence(timeout: 5))
        XCTAssertFalse(update.isEnabled)
    }

    @MainActor func testAgentsCollapseSwitchSearchAndRestore() {
        open("agents", route: "agents?list=agents", extra: ["-agents.layout.agents", "gallery"])
        let menu = app.buttons["agents.onDeck.menu"]
        let tabs = app.buttons.matching(identifier: "agents.onDeck.tab")
        let agents = app.buttons["agents.switch.agents"]
        let bangboos = app.buttons["agents.switch.bangboos"]
        let options = app.buttons["agents.onDeck.options"]
        // A previous run may have left the saved layout collapsed.
        if options.waitForExistence(timeout: 2) {
            options.tap()
            app.buttons["Show main card"].tap()
        }
        XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 12))
        menu.tap()
        app.buttons["Collapse"].tap()
        XCTAssertTrue(bangboos.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(tabs.count, 0)
        XCTAssertFalse(menu.exists)
        XCTAssertTrue(agents.isSelected)
        let search = app.descendants(matching: .any)["Find an agent"].firstMatch
        search.tap()
        XCTAssertTrue(bangboos.waitForNonExistence(timeout: 4))
        app.buttons["Close search"].tap()
        XCTAssertTrue(bangboos.wait(for: \.isHittable, toEqual: true, timeout: 5))
        bangboos.tap()
        XCTAssertTrue(bangboos.wait(for: \.isSelected, toEqual: true, timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["Find a Bangboo"].firstMatch.exists)
        options.tap()
        XCTAssertTrue(agents.exists)
        app.buttons["Show main card"].tap()
        XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let returnTab = tabs.matching(NSPredicate(format: "label == 'Agents'")).firstMatch
        XCTAssertTrue(returnTab.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(menu.label, "Choose featured Bangboo")
        XCTAssertFalse(agents.exists)
        XCTAssertFalse(options.exists)
    }

    @MainActor func testAgentsTopDrawerHidesAndRestoresSearchAndSort() {
        open("agents", route: "agents?list=agents")
        let drawer = app.descendants(matching: .any)["publicHead.drum"]
        let search = app.descendants(matching: .any)["Find an agent"].firstMatch
        let sort = app.buttons["View and sort"]
        XCTAssertTrue(search.wait(for: \.isHittable, toEqual: true, timeout: 10), app.debugDescription)
        XCTAssertTrue(sort.isHittable)
        drawer.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 4))
        XCTAssertTrue(sort.waitForNonExistence(timeout: 4))
        drawer.tap()
        XCTAssertTrue(search.wait(for: \.isHittable, toEqual: true, timeout: 4))
        XCTAssertTrue(sort.wait(for: \.isHittable, toEqual: true, timeout: 4))
    }

    @MainActor func testSidebarSwipeOverAgentsGalleryDoesNotOpenBuild() {
        open("agents", extra: ["-agents.layout.agents", "gallery", "-StationDrawerTrace"])
        checkSidebarSwipe(over: "Yixuan, level ")
    }

    @MainActor func testSidebarSwipeOverCodexLedgerDoesNotOpenDossier() {
        open("codex", route: "codex?category=bosses", extra: ["-codex.layout.bosses", "ledger", "-StationDrawerTrace"])
        checkSidebarSwipe(over: "Corrupted Overlord Pompey, Stage 1")
    }

    @MainActor private func checkSidebarSwipe(over prefix: String) {
        let item = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        XCTAssertTrue(item.wait(for: \.isHittable, toEqual: true, timeout: 10), app.debugDescription)
        let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 24, dy: item.frame.midY))
        start.press(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: 240, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0)
        let close = app.buttons["sidebar.close"]
        let trace = app.descendants(matching: .any)["stationDrawer.trace"]
        XCTAssertTrue(close.wait(for: \.isEnabled, toEqual: true, timeout: 4), app.debugDescription)
        XCTAssertFalse(trace.exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.45)).tap()
        XCTAssertTrue(item.wait(for: \.isHittable, toEqual: true, timeout: 4))
        XCTAssertFalse(trace.exists)
        start.tap()
        XCTAssertTrue(trace.waitForExistence(timeout: 5), "A tap at the same point should open the drawer")
    }

    @MainActor func testBangbooPortraitExpandsAndOutsideTapDismisses() {
        open("agents-bangboos", route: "agents?sheet=bangboo&bangboo=54004", extra: ["-StationDrawerTrace"])
        let trace = drawerTrace()
        waitFor("land.half", in: trace)
        let portrait = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.width * 0.72, dy: trace.frame.minY + 140))
        portrait.press(forDuration: 0.04, thenDragTo: portrait.withOffset(CGVector(dx: 0, dy: -360)),
                       withVelocity: .fast, thenHoldForDuration: 0)
        let log = waitFor("land.large", in: trace)
        drag(from: trace.frame.minY + 110, by: 340, speed: .slow)
        waitFor("land.half", in: trace, after: log.count)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.27)).tap()
        XCTAssertTrue(trace.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.buttons["sidebar.open"].wait(for: \.isHittable, toEqual: true, timeout: 4))
    }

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

    @MainActor func testChangingTheInspectedIconClearsTheLastFailure() {
        open("settings")
        _ = text("Settings")
        let lab = app.buttons["Ceremony Lab"]
        for _ in 0..<5 where !lab.isHittable { app.swipeUp() }
        XCTAssertTrue(lab.isHittable)
        lab.tap()
        let picker = app.buttons["public.lab.route"]
        XCTAssertTrue(picker.wait(for: \.isHittable, toEqual: true, timeout: 8))
        picker.tap()
        let failure = app.buttons["Icon didn’t change"]
        let middle = app.buttons["Choose a Proxy"]
        XCTAssertTrue(middle.wait(for: \.isHittable, toEqual: true, timeout: 5))
        // Keep the gesture inside the menu after the original row scrolls offscreen.
        let frame = middle.frame
        let center = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY))
        let start = center.withOffset(CGVector(dx: 0, dy: 120))
        let end = center.withOffset(CGVector(dx: 0, dy: -170))
        for _ in 0..<3 where !failure.isHittable {
            start.press(forDuration: 0, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        }
        XCTAssertTrue(failure.wait(for: \.isHittable, toEqual: true, timeout: 5))
        failure.tap()
        app.buttons["public.lab.open"].tap()

        let retry = app.buttons["Try Again"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["Alley Cat icon"].tap()
        let preview = app.descendants(matching: .any)["public.icons.inspector.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        preview.swipeLeft()
        app.buttons["public.icons.inspector.back"].tap()
        let use = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Use '")).firstMatch
        XCTAssertTrue(use.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(retry.exists)
        use.tap()
        XCTAssertTrue(app.buttons["On your Home Screen"].waitForExistence(timeout: 5))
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

    @MainActor func testFixtureSignInRecoversAfterAnEmptyCheckAndReload() {
        open("account-cold-start")
        let start = app.buttons["Sign in with HoYoLAB"]
        XCTAssertTrue(start.wait(for: \.isHittable, toEqual: true, timeout: 15))
        start.tap()

        let check = app.buttons["I'm signed in"]
        XCTAssertTrue(check.wait(for: \.isHittable, toEqual: true, timeout: 10))
        check.tap()
        XCTAssertTrue(app.buttons["Not signed in yet · Check again"].waitForExistence(timeout: 5))
        app.buttons["Reload"].tap()
        XCTAssertTrue(check.wait(for: \.isHittable, toEqual: true, timeout: 10))

        // Only the local fixture page exposes this control. No credentials or real sign-in are involved.
        let fixture = app.webViews.buttons["Sign in as the fixture Proxy"]
        XCTAssertTrue(fixture.wait(for: \.isHittable, toEqual: true, timeout: 10))
        fixture.tap()
        XCTAssertTrue(app.staticTexts["Enka showcase"].waitForExistence(timeout: 15))
        XCTAssertFalse(start.exists)
        XCTAssertFalse(fixture.exists)
    }

    @MainActor func testAccountDismissFromSources() {
        open("account", route: "today?sheet=account")
        interruptThenDismiss(text("Enka showcase"))
    }

    @MainActor func testColdAccountDismissFromContent() {
        open("account-cold-start")
        interruptThenDismiss(text("LINK YOUR PROXY"))
    }

    @MainActor func testSharedEngineOpensOnTheAgentBeingInspected() {
        open("agents", route: "agents?sheet=build&agent=1411&tab=discs")
        let engine = app.buttons["build.discs.engine"]
        XCTAssertTrue(engine.wait(for: \.isHittable, toEqual: true, timeout: 15))
        engine.tap()
        let owner = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "wEngine.build.")).firstMatch
        XCTAssertTrue(owner.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertEqual(owner.identifier, "wEngine.build.1411")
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

    @MainActor func testCodexReturnsToTheLastBuildAfterWrapping() {
        open("codex", route: "codex?category=agents", extra: ["-StationDrawerTrace", "-codex.layout.agents", "gallery",
                                                             "-codex.layout.agents.sort", "level",
                                                             "-codex.layout.agents.restore", "none"])
        func card(_ name: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch
        }
        let first = card("Astra Yao")
        XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 10))
        first.tap()
        let trace = drawerTrace()
        waitFor("land.half", in: trace)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let left = origin.withOffset(CGVector(dx: 70, dy: trace.frame.minY + 150))
        left.press(forDuration: 0.01, thenDragTo: left.withOffset(CGVector(dx: app.frame.width - 140, dy: 0)))
        XCTAssertTrue(app.staticTexts["NOT GRADED"].waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        XCTAssertTrue(trace.waitForNonExistence(timeout: 5))
        XCTAssertTrue(card("Seth").wait(for: \.isHittable, toEqual: true, timeout: 6))
    }

    @MainActor func testPagingBetweenGradedAndEmptyBuildsKeepsHalfHeight() {
        open("agents", route: Self.build, extra: ["-StationDrawerTrace"])
        let trace = drawerTrace()
        waitFor("land.half", in: trace)
        let half = trace.frame.minY
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let left = origin.withOffset(CGVector(dx: 70, dy: half + 150))
        let right = origin.withOffset(CGVector(dx: app.frame.width - 70, dy: half + 150))
        left.press(forDuration: 0.01, thenDragTo: right)
        XCTAssertTrue(app.staticTexts["NOT GRADED"].waitForExistence(timeout: 4))
        XCTAssertEqual(trace.frame.minY, half, accuracy: 2)
        right.press(forDuration: 0.01, thenDragTo: left)
        XCTAssertTrue(app.staticTexts["NOT GRADED"].waitForNonExistence(timeout: 4))
        XCTAssertEqual(trace.frame.minY, half, accuracy: 2)
    }

    @MainActor func testBuildTabsStayAtBottomWhileReadingKit() {
        open("agents", route: Self.build, extra: ["-AgentDrawerBoard", "04.6"])
        let kit = app.buttons["build.tab.kit"]
        XCTAssertTrue(kit.wait(for: \.isHittable, toEqual: true, timeout: 10))
        let y = kit.frame.midY
        XCTAssertGreaterThan(y, app.frame.height * 0.8)
        kit.tap()
        let skills = text("Skills")
        let headerY = skills.frame.midY
        drag(from: app.frame.height * 0.75, by: -220, speed: .fast)
        XCTAssertTrue(skills.isHittable)
        XCTAssertEqual(skills.frame.midY, headerY, accuracy: 2)
        XCTAssertEqual(kit.frame.midY, y, accuracy: 2)
        app.buttons["build.tab.stats"].tap()
        XCTAssertTrue(text("Outside combat").isHittable)
        XCTAssertEqual(kit.frame.midY, y, accuracy: 2)
    }

    @MainActor func testMarkSupportReplacesGradeAndCanBeUndone() {
        open("agents", route: "agents?sheet=build&agent=1311", extra: ["-AgentDrawerBoard", "04.2"])
        let menu = app.buttons["Build actions"]
        let help = app.buttons["build.grade.help"]
        XCTAssertTrue(help.wait(for: \.isHittable, toEqual: true, timeout: 12))
        menu.tap()
        XCTAssertTrue(app.buttons["Highlight"].waitForExistence(timeout: 4))
        app.buttons["Mark Support"].tap()
        let skillGoals = app.buttons["build.support.skills"]
        XCTAssertTrue(skillGoals.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertFalse(help.exists)
        skillGoals.tap()
        app.buttons["Chain 12"].tap()
        XCTAssertTrue(skillGoals.wait(for: \.isHittable, toEqual: true, timeout: 4))
        menu.tap()
        app.buttons["Unmark Support"].tap()
        XCTAssertTrue(help.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertFalse(skillGoals.exists)
    }

    @MainActor func testDriveDiscPartitionsOpenAndCloseTogether() {
        open("codex", route: "codex?sheet=driveDisc&id=32700", board: "06.3")
        let toggle = app.buttons["driveDisc.partitions"]
        let partner = app.buttons["driveDisc.partner"]
        let headings = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'PARTITION '"))
        XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 15))
        XCTAssertEqual(toggle.label, "See partitions")
        XCTAssertEqual(headings.count, 0)
        XCTAssertTrue(partner.exists)
        XCTAssertGreaterThan(partner.frame.minY, toggle.frame.maxY)
        let top = toggle.frame.minY
        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Hide partitions", timeout: 3))
        XCTAssertEqual(headings.count, 6)
        XCTAssertEqual(toggle.frame.minY, top, accuracy: 2)
        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "See partitions", timeout: 3))
        XCTAssertEqual(headings.count, 0)
        XCTAssertEqual(toggle.frame.minY, top, accuracy: 2)
    }

    @MainActor func testGradeBreakdownOpensFromOverview() {
        open("agents", route: Self.build, extra: ["-AgentDrawerBoard", "04.1"])
        let meter = app.buttons["build.grade.expand"]
        XCTAssertTrue(meter.wait(for: \.isHittable, toEqual: true, timeout: 12))
        XCTAssertGreaterThan(meter.frame.width, app.frame.width * 0.8)
        meter.tap()
        let button = app.buttons["build.grade.help"]
        XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 12))
        button.tap()
        XCTAssertTrue(text("Effective rolls").isHittable)
        XCTAssertTrue(text("Grade thresholds").isHittable)
        XCTAssertTrue(text("W-Engines and skills don’t directly affect your grade.").isHittable)
        XCTAssertTrue(app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH 'Disc 1,'")).firstMatch.exists)
    }

    @MainActor func testBossPagesFollowScreenSwipeAndTabScrub() {
        open("codex", route: "codex?sheet=boss&boss=Dead%20End%20Butcher", board: "06.3")
        let cycle = app.buttons["bossDossier.tab.thisCycle"]
        let intel = app.buttons["bossDossier.tab.bossIntel"]
        let runs = app.buttons["bossDossier.tab.yourRuns"]
        XCTAssertTrue(cycle.wait(for: \.isHittable, toEqual: true, timeout: 12))
        let screen = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.18))
        screen.press(forDuration: 0.02, thenDragTo: screen.withOffset(CGVector(dx: -app.frame.width * 0.6, dy: 0)))
        XCTAssertTrue(intel.wait(for: \.isSelected, toEqual: true, timeout: 5))
        intel.press(forDuration: 0.05, thenDragTo: runs)
        XCTAssertTrue(runs.wait(for: \.isSelected, toEqual: true, timeout: 5))
        cycle.tap()
        XCTAssertTrue(cycle.wait(for: \.isSelected, toEqual: true, timeout: 5))
    }

    @MainActor func testDiscDetailFollowsTheSelectedRollGrade() {
        open("agents", route: Self.build + "&tab=discs", extra: ["-AgentDrawerBoard", "04.2"])
        let grade = app.staticTexts["build.discs.grade"]
        XCTAssertTrue(grade.wait(for: \.isHittable, toEqual: true, timeout: 15))
        for (slot, tier) in [(3, "GOD"), (2, "SS"), (5, "S")] {
            app.buttons["build.discs.slot.\(slot)"].tap()
            XCTAssertTrue(grade.wait(for: \.label, toEqual: "Disc grade \(tier)", timeout: 4))
        }
    }

    @MainActor func testBuildPagesFollowScreenSwipeAndTabScrub() {
        open("agents", route: Self.build, extra: ["-AgentDrawerBoard", "04.2"])
        let overview = app.buttons["build.tab.overview"]
        let stats = app.buttons["build.tab.stats"]
        let discs = app.buttons["build.tab.discs"]
        XCTAssertTrue(overview.wait(for: \.isHittable, toEqual: true, timeout: 10))
        let hero = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.19))
        hero.press(forDuration: 0.02, thenDragTo: hero.withOffset(CGVector(dx: -app.frame.width * 0.6, dy: 0)))
        XCTAssertTrue(stats.wait(for: \.isSelected, toEqual: true, timeout: 4))
        XCTAssertTrue(text("Outside combat").isHittable)
        stats.press(forDuration: 0.05, thenDragTo: discs)
        XCTAssertTrue(discs.wait(for: \.isSelected, toEqual: true, timeout: 4))
        let engine = app.buttons["build.discs.engine"]
        XCTAssertTrue(engine.wait(for: \.isHittable, toEqual: true, timeout: 4))
        let y = engine.frame.midY
        drag(from: app.frame.height * 0.7, by: -90, speed: .slow)
        XCTAssertEqual(engine.frame.midY, y, accuracy: 2)
        discs.press(forDuration: 0.05, thenDragTo: overview)
        XCTAssertTrue(overview.wait(for: \.isSelected, toEqual: true, timeout: 4))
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

    @MainActor func testFullBuildStaysSolidAfterExpandingAndDismissingGradeDetails() {
        open("agents", route: Self.build, extra: ["-StationDrawerTrace", "-AgentDrawerBoard", "04.2"])
        let help = app.buttons["build.grade.help"]
        XCTAssertTrue(help.wait(for: \.isHittable, toEqual: true, timeout: 15))
        help.tap()
        let chart = text("Effective rolls")
        let initial = chart.frame.midY
        drag(from: initial, by: -300, speed: .fast)
        XCTAssertLessThan(chart.frame.midY, initial - 100)
        drag(from: chart.frame.midY, by: 300, speed: .slow, hold: 0.3)
        if chart.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.18)).tap() }
        XCTAssertTrue(help.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let log = events(drawerTrace())
        XCTAssertEqual(log.last { $0.hasPrefix("ground.") }, "ground.solid", "\(log)")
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

    /// The lip remains interactive, and a tap below the open drawer closes it without reaching the page.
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
        app.launchArguments = ["-PublicFixture", fixture, "-PublicFixtureRemoteArt", "0",
                               "-StationPerfHUD", "0", "-SidebarStaticBackdrop", "1"]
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
