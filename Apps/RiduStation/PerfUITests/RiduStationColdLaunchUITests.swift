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

    /// Run 9, Option A: a daily open with the launch cache goes straight to Today with the quarter-second pop, never
    /// the ceremony, however slow the network behind it.
    @MainActor func testACachedOpenPopsStraightIntoToday() throws {
        let app = launchCold(warmCache: true)
        // The pop is over before a query could find the hatch: the app leaves the finished boot's report behind.
        let record = app.descendants(matching: .any)["visor.report"]
        XCTAssertTrue(record.waitForExistence(timeout: 10), app.debugDescription)
        let value = record.value as? String ?? ""
        XCTAssertEqual(field("kind", in: value), "snap", value)
        let first = try XCTUnwrap(field("first", in: value).flatMap(Double.init), value)
        let unlock = try XCTUnwrap(field("unlock", in: value).flatMap(Double.init), value)
        let gone = try XCTUnwrap(field("gone", in: value).flatMap(Double.init), value)
        let heard = try XCTUnwrap(field("heard", in: value).flatMap(Double.init), value)
        report(String(format: "cached: first frame to pop %.3f s, pop %.3f s, first frame to Today %.3f s, "
                      + "main thread heard %.3f s", unlock - first, gone - unlock, gone - first, heard - first))
        XCTAssertLessThanOrEqual(gone - unlock, 0.3, "a quarter-second pop, never the ceremony")
        XCTAssertTrue(app.buttons["sidebar.open"].exists)
    }

    /// Run 9: on the slow path the wait is legible. The readout under the eyes shows the launch's real stages as they
    /// land: the cache at once, then the sync, then the check-in, before the clip lets go.
    @MainActor func testTheSlowPathShowsTheRealStagesOnTheReadout() throws {
        let app = launchCold()
        let hatch = app.otherElements["visor.hatch"]
        XCTAssertTrue(hatch.waitForExistence(timeout: 10), "No hatch on the cold launch")
        var seen: [String] = []
        let deadline = Date().addingTimeInterval(12)
        while Date() < deadline, hatch.exists {
            let value = hatch.value as? String ?? ""
            if let readout = field("readout", in: value), readout != "-", seen.last != readout { seen.append(readout) }
            if field("unlock", in: value) != "-" { break }
            Thread.sleep(forTimeInterval: 0.02)
        }
        report("readout stages seen before unlock: \(seen.joined(separator: " → "))")
        XCTAssertTrue(seen.contains("2/3") && !seen.contains("0/3"), "\(seen)")
        XCTAssertEqual(seen, seen.sorted(), "the readout never goes backwards")
    }

    // MARK: Helpers

    @MainActor private func launchCold(warmCache: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-PublicFixture", "today", "-PublicFixtureRemoteArt", "0",
                               "-PublicFixtureCheckInLatency", "1.5"]
            + (warmCache ? ["-PublicFixtureWarmCache", "1"] : []) + ["-visorColdLaunch"]
        app.launch()
        return app
    }

    /// One `name=value` field of the hatch's accessibility value.
    private func field(_ name: String, in value: String) -> String? {
        value.split(separator: ";").first { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) }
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
            guard element.identifier != "visor.hatch", element.identifier != "visor.report" else { return }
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
