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
        let trees = "\nAt unlock:\n\(atUnlock.joined(separator: "\n"))\n3 s later:\n\(later.joined(separator: "\n"))"
        XCTAssertEqual(added, [], "Appeared after unlock" + trees)
        XCTAssertEqual(removed, [], "Gone after unlock" + trees)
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

    /// Run 10, Poteto on 8195b71: a cached open popped onto a half-drawn Today (black, then "BATTERY UNAVAILABLE" or
    /// an empty deck) and the deck drew itself in over the next seconds. A cached open reveals Today complete and still.
    /// The accessibility tree lists cards before they are drawn, so the test also looks at the screen itself: the
    /// first screenshot after the hatch's last frame must match the screen three seconds later, outside values that
    /// change in place. And for those three seconds no element is added, removed or moved.
    @MainActor func testACachedOpenRevealsACompleteStillToday() throws {
        let app = launchCold(warmCache: true, launch: false)
        // Screenshots only, on their own thread from before the launch: `launch()` waits for the app to go idle, and
        // the display is read without the app's help, so neither can hold them back past the reveal.
        let camera = ScreenRecorder(maxSeconds: 30)
        camera.start()
        app.launch()
        let record = app.descendants(matching: .any)["visor.report"]
        XCTAssertTrue(record.waitForExistence(timeout: 5), app.debugDescription)
        let value = record.value as? String ?? ""
        let gone = try XCTUnwrap(field("gone", in: value).flatMap(Double.init), value)
        let shots = camera.finish(after: gone)
        let gaps = zip(shots, shots.dropFirst()).map { $1.at - $0.at }.sorted()
        let span = (shots.last?.at ?? 0) - (shots.first?.at ?? 0)
        report(String(format: "screenshots: %d over %.1f s, median gap %.3f s, worst %.3f s", shots.count, span,
                      gaps.isEmpty ? 0 : gaps[gaps.count / 2], gaps.last ?? 0))
        let atReveal = try layout(of: app)
        let revealShot = try XCTUnwrap(shots.first { $0.at >= gone }, "no screenshot after the reveal at \(gone)")
        let wait = gone + 3 - Date().timeIntervalSince1970
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        let settled = XCUIScreen.main.screenshot()
        let changed = Self.changedShare(revealShot.image, Self.thumbnail(settled.image))
        let later = try layout(of: app)
        let battery = atReveal.contains { $0.hasPrefix("button|Battery ") }
        // Version broadcasts have no tap destination (`TodayBroadcastChannel.destination == nil`), so the viewport
        // exposes a combined non-button accessibility element rather than a button.
        let broadcast = atReveal.contains {
            $0.hasPrefix("other|Version ") || $0.hasPrefix("staticText|Version ")
        }
        let before = Set(atReveal.map(Self.shape)), after = Set(later.map(Self.shape))
        let added = later.filter { !before.contains(Self.shape($0)) }
        let removed = atReveal.filter { !after.contains(Self.shape($0)) }
        report(String(format: "cached reveal: screenshot %.3f s after the last hatch frame, %.1f%% of the screen changed "
                      + "by 3 s later; battery %@, broadcast %@; elements %d then %d, added %d, removed %d",
                      revealShot.at - gone, changed * 100, "\(battery)", "\(broadcast)", atReveal.count, later.count,
                      added.count, removed.count))
        let sections = field("sections", in: value) ?? ""
        report("Today sections the hatch opened onto: \(sections)")
        for (name, image) in [("reveal-thumbnail", Self.image(revealShot.image)), ("reveal", revealShot.screenshot.image),
                              ("reveal+3s", settled.image)] {
            let attachment = XCTAttachment(image: image)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        XCTAssertLessThan(changed, Self.valueShare, "Today was still drawing at the reveal")
        XCTAssertTrue(sections.contains("battery") && sections.contains("broadcast:"), value)
        XCTAssertTrue(battery && broadcast, "Not on screen at the reveal:\n\(atReveal.joined(separator: "\n"))")
        XCTAssertEqual(added, [], "Appeared or moved after the reveal")
        XCTAssertEqual(removed, [], "Gone or moved after the reveal")
    }

    /// The share of a settled Today that values changing in place may repaint: the head readout, the battery figures
    /// and the check-in strip together, on the 40 by 87 thumbnail.
    private static let valueShare = 0.08

    /// The screen at 40 by 87, grey.
    nonisolated static func thumbnail(_ image: UIImage) -> [UInt8] {
        guard let cg = image.cgImage else { return [] }
        var pixels = [UInt8](repeating: 0, count: 40 * 87)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: 40, height: 87, bitsPerComponent: 8, bytesPerRow: 40,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.interpolationQuality = .medium
            context?.draw(cg, in: CGRect(x: 0, y: 0, width: 40, height: 87))
        }
        return pixels
    }

    private static func image(_ thumbnail: [UInt8]) -> UIImage {
        let data = Data(thumbnail) as CFData
        let cg = CGImage(width: 40, height: 87, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 40,
                         space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                         provider: CGDataProvider(data: data)!, decode: nil, shouldInterpolate: false,
                         intent: .defaultIntent)!
        return UIImage(cgImage: cg)
    }

    /// The share of thumbnail cells whose grey moved by more than a tenth.
    private static func changedShare(_ a: [UInt8], _ b: [UInt8]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 1 }
        return Double(zip(a, b).filter { abs(Int($0) - Int($1)) > 25 }.count) / Double(a.count)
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

    @MainActor private func launchCold(warmCache: Bool = false, launch: Bool = true) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-PublicFixture", "today", "-PublicFixtureRemoteArt", "0",
                               "-PublicFixtureCheckInLatency", "1.5", "-SidebarStaticBackdrop", "1"]
            + (warmCache ? ["-PublicFixtureWarmCache", "1"] : []) + ["-visorColdLaunch"]
        if launch { app.launch() }
        return app
    }

    /// An element's place and kind, with its value left out: digits never count, and a text's words and width may
    /// change where it stands. A card that appears, goes or moves still changes its shape.
    private static func shape(_ line: String) -> String {
        let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4 else { return line }
        let frame = parts[3].split(separator: ",")
        if parts[0] == "staticText", frame.count == 4 { return "staticText|\(parts[2])|\(frame[1]),\(frame[3])" }
        let label = parts[1].replacingOccurrences(of: "[0-9]", with: "#", options: .regularExpression)
        return [parts[0], label, parts[2], parts[3]].joined(separator: "|")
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
        func visit(_ element: XCUIElementSnapshot, in parent: XCUIElementSnapshot? = nil) {
            guard element.identifier != "visor.hatch", element.identifier != "visor.report" else { return }
            let frame = element.frame
            // A button's own label, which XCUI lists as a text child on some snapshots and not on others (run 10: the
            // pass well's "Store" and "TOTAL COLLECTED" came and went across runs), is the button, counted once.
            let ownLabel = element.elementType == .staticText && parent?.elementType == .button
                && parent?.label == element.label && parent?.frame == frame
            if !ownLabel, !element.label.isEmpty || !element.identifier.isEmpty, frame.intersects(bounds), frame.width > 0 {
                let type = Self.typeName(element.elementType)
                lines.append(String(format: "%@|%@|%@|%.0f,%.0f,%.0f,%.0f", type, element.label, element.identifier,
                                    frame.minX, frame.minY, frame.width, frame.height))
            }
            element.children.forEach { visit($0, in: element) }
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

/// Screenshots on a background thread, each stamped in seconds since 1970 as it was taken.
nonisolated final class ScreenRecorder: @unchecked Sendable {
    private let maxSeconds: Double
    private let lock = NSLock()
    private var stopAfter: Double?
    private var shots: [(at: Double, image: [UInt8], screenshot: XCUIScreenshot)] = []
    private let done = DispatchSemaphore(value: 0)

    init(maxSeconds: Double) { self.maxSeconds = maxSeconds }

    func start() {
        let thread = Thread { [self] in
            let deadline = Date().addingTimeInterval(maxSeconds)
            while Date() < deadline {
                let at = Date().timeIntervalSince1970
                let screenshot = XCUIScreen.main.screenshot()
                let image = RiduStationColdLaunchUITests.thumbnail(screenshot.image)
                let shouldStop = lock.withLock { () -> Bool in
                    shots.append((at, image, screenshot))
                    return stopAfter.map { at >= $0 } ?? false
                }
                if shouldStop { break }
            }
            done.signal()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func finish(after timestamp: Double) -> [(at: Double, image: [UInt8], screenshot: XCUIScreenshot)] {
        lock.withLock { stopAfter = timestamp }
        done.wait()
        return lock.withLock { shots }
    }
}
