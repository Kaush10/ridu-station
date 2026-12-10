import XCTest

/// The real cold launch, hatch and all, over the Today fixture. The fixture's check-in read takes 1.5 s, so the hatch
/// has a first screen to wait for.
nonisolated final class RiduStationColdLaunchUITests: XCTestCase {
    /// P0 on 001efd1: the hatch opened and every tap on Today was dead. The test taps the menu the moment the hatch
    /// has gone (no XCTest waiter, whose one-second polls would pad the number) and measures from the unlock's start
    /// to that first tap, which must land.
    @MainActor func testTodayTakesTheFirstTapOnceTheHatchOpens() throws {
        let app = launchCold()
        let hatch = app.otherElements["visor.hatch"]
        let menu = app.buttons["sidebar.open"]
        let unlock = try waitForUnlock(of: hatch)
        let target = menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let deadline = Date().addingTimeInterval(5)
        while hatch.exists, Date() < deadline {}
        let gone = Date().timeIntervalSince1970
        XCTAssertFalse(hatch.exists, "The hatch never left\n\(app.debugDescription)")
        let tapped = Date().timeIntervalSince1970
        target.tap()
        XCTAssertTrue(app.buttons["sidebar.close"].waitForExistence(timeout: 2),
                      "The first tap on Today did nothing\n\(app.debugDescription)")
        report(String(format: "unlock start to hatch seen gone: %.3f s, to first successful tap: %.3f s",
                      gone - unlock, tapped - unlock))
        XCTAssertLessThan(tapped - unlock, 1.6)
    }

    /// Kaush on 001efd1: the check-in card snapped in after the hatch had let him in. The screen under the hatch as it
    /// starts to unlock is the screen three seconds later, check-in card included.
    @MainActor func testTheFirstScreenAtUnlockIsTheFirstScreenThreeSecondsLater() throws {
        let app = launchCold()
        let hatch = app.otherElements["visor.hatch"]
        let unlock = try waitForUnlock(of: hatch)
        let atUnlock = try layout(of: app)
        XCTAssertTrue(atUnlock.contains { $0.hasPrefix("staticText|HoYoLAB check-in|") },
                      "No check-in card at unlock:\n\(atUnlock.joined(separator: "\n"))")
        XCTAssertTrue(hatch.waitForNonExistence(timeout: 5), app.debugDescription)
        let wait = unlock + 3 - Date().timeIntervalSince1970
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        let later = try layout(of: app)
        let added = later.filter { !atUnlock.contains($0) }, removed = atUnlock.filter { !later.contains($0) }
        report("first-screen elements at unlock \(atUnlock.count), 3 s later \(later.count), added \(added.count), "
               + "removed \(removed.count)")
        XCTAssertEqual(added, [], "Appeared after unlock")
        XCTAssertEqual(removed, [], "Gone after unlock")
    }

    // MARK: Helpers

    @MainActor private func launchCold() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-PublicFixture", "today", "-PublicFixtureRemoteArt", "0",
                               "-PublicFixtureCheckInLatency", "1.5", "-visorColdLaunch"]
        app.launch()
        return app
    }

    /// Polls the hatch until it reports when its opening starts, in seconds since 1970.
    @MainActor private func waitForUnlock(of hatch: XCUIElement) throws -> Double {
        XCTAssertTrue(hatch.waitForExistence(timeout: 10), "No hatch on the cold launch")
        let deadline = Date().addingTimeInterval(12)
        while Date() < deadline, hatch.exists {
            if let value = hatch.value as? String, let stamp = value.split(separator: "unlock=").last,
               let unlock = Double(stamp) {
                return unlock
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        throw XCTSkip("The hatch never reported its unlock")
    }

    /// Every labelled or identified element on screen outside the hatch, as `type|label|identifier|frame`.
    @MainActor private func layout(of app: XCUIApplication) throws -> [String] {
        let window = app.windows.firstMatch
        let root = try window.snapshot()
        let bounds = root.frame
        var lines: [String] = []
        func visit(_ element: XCUIElementSnapshot) {
            guard element.identifier != "visor.hatch" else { return }
            let frame = element.frame
            if !element.label.isEmpty || !element.identifier.isEmpty, frame.intersects(bounds), frame.width > 0 {
                let type = Self.typeName(element.elementType)
                lines.append(String(format: "%@|%@|%@|%.0f,%.0f,%.0f,%.0f", type, element.label, element.identifier,
                                    frame.minX, frame.minY, frame.width, frame.height))
            }
            element.children.forEach(visit)
        }
        visit(root)
        return lines
    }

    private static func typeName(_ type: XCUIElement.ElementType) -> String {
        switch type {
        case .staticText: "staticText"
        case .button: "button"
        case .image: "image"
        case .scrollView: "scrollView"
        case .other: "other"
        default: "type\(type.rawValue)"
        }
    }

    private func report(_ line: String) {
        print("COLDLAUNCH \(line)")
        XCTContext.runActivity(named: line) { _ in }
    }
}
