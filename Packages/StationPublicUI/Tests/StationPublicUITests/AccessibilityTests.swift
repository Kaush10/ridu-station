#if canImport(UIKit)
import Darwin
import StationCore
import StationDesignKit
import SwiftUI
import Testing
import UIKit
@testable import StationPublicUI

@MainActor
@Suite(.serialized)
struct AccessibilityTests {
    @Test func aCodeThatNeedsTheAccountIsOneButtonVoiceOverCanActivate() async throws {
        let redemption = CodeRedemption(accountLinked: true).on(.youTapRedeem).on(.serverAnswered(.sessionExpired))
        let code = EventsBoard.Code(code: "NEWERIDU34", rewards: [], expires: nil, status: .new(redemption))
        let line = EventsCodeLine(code, now: Date(timeIntervalSince1970: 0), format: EventsFormat(region: .america))
        var signIns = 0

        let elements = try await accessibilityElements(of: EventsCodeRow(code: code, line: line, place: .sheet) { signIns += 1 })

        let row = try #require(elements.first)
        #expect(elements.count == 1)
        #expect(row.accessibilityTraits.contains(.button))
        #expect(row.accessibilityLabel?.contains("NEWERIDU34") == true)
        #expect(row.accessibilityActivate())
        #expect(signIns == 1)
    }

    @Test func everyTimelineItemActivatesItsOwnPick() async throws {
        let start = Date(timeIntervalSince1970: 0)
        let lane = PlayheadLane(id: "events", kicker: "Events", rows: [[
            PlayheadItem(id: "first", start: start, end: start.addingTimeInterval(40), kind: .bar(.upcoming)),
            PlayheadItem(id: "second", start: start.addingTimeInterval(60), end: start.addingTimeInterval(100),
                         kind: .bar(.upcoming)),
        ]])
        var picked: [String] = []
        let strip = PlayheadStrip(lanes: [lane], domain: start...start.addingTimeInterval(100),
                                  now: start.addingTimeInterval(50), ticks: []) { picked.append($0.id) }

        let buttons = try await accessibilityElements(of: strip).filter { $0.accessibilityTraits.contains(.button) }

        #expect(buttons.count == 2)
        for button in buttons { _ = button.accessibilityActivate() }
        #expect(picked == ["first", "second"])
    }

    @Test func thePageHeadIsAHeadingThatVoiceOverCanOpen() async throws {
        var detent = HeadDetent.compact
        let head = NavigationStack {
            PublicHead(detent: Binding(get: { detent }, set: { detent = $0 }), lip: .green, readout: "11 BOSSES",
                       title: "Codex") { Text("Codex") } medium: { Color.clear.frame(height: 200) } content: { Color.clear }
        }

        // The head sits in the navigation bar, outside the hosted view's own elements.
        let drum = try #require(try await accessibilityElements(of: head, in: \.window).first {
            $0.value(forKey: "accessibilityIdentifier") as? String == "publicHead.drum"
        })

        #expect(drum.accessibilityTraits.contains([.header, .button]))
        #expect(drum.accessibilityActivate())
        #expect(detent == .medium)
    }

    @Test(arguments: [(DynamicTypeSize.large, true), (.accessibility3, false)])
    func aLimitedLineHoldsAtTheDefaultSizeAndWrapsAboveIt(size: DynamicTypeSize, staysOnOneLine: Bool) {
        func height(_ words: String) -> CGFloat {
            let view = Text(words).publicText(PublicType.rowTitle).publicLineLimit().environment(\.dynamicTypeSize, size)
            return UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 120, height: 2000)).height
        }

        #expect((height("A redemption code that cannot fit on one line") == height("Code")) == staysOnOneLine)
    }

    @Test func aCompactKeyTakesAFullTouchWithoutGrowing() async throws {
        let key = MetalKey("Scout", compact: true) {}

        let element = try #require(try await accessibilityElements(of: key).first)

        #expect(element.accessibilityFrame.height == PublicMetric.tap)
        #expect(UIHostingController(rootView: key).sizeThatFits(in: CGSize(width: 300, height: 300)).height == PublicMetric.keyCompact)
    }

    @Test func aRaisedChromeKeyKeepsTheKeysSizeTouchAndOneAction() async throws {
        var retries = 0
        let plain = Button("Try again") {}.buttonStyle(.publicKey(.metal, compact: true))
        let chrome = Button("Try again") { retries += 1 }.buttonStyle(.publicKey(.metal, compact: true, chromePress: true))

        let element = try #require(try await accessibilityElements(of: chrome).first)

        #expect(element.accessibilityFrame.height == PublicMetric.tap)
        #expect(UIHostingController(rootView: chrome).sizeThatFits(in: CGSize(width: 300, height: 300))
            == UIHostingController(rootView: plain).sizeThatFits(in: CGSize(width: 300, height: 300)))
        #expect(element.accessibilityActivate())
        #expect(retries == 1)
    }

    private func accessibilityElements(of view: some View,
                                       in root: KeyPath<Hosted, UIView> = \.view) async throws -> [NSObject] {
        #if targetEnvironment(simulator)
        let simulatorRoot = ProcessInfo.processInfo.environment["IPHONE_SIMULATOR_ROOT", default: ""]
        let library = try #require(dlopen(simulatorRoot + "/usr/lib/libAccessibility.dylib", RTLD_LAZY | RTLD_LOCAL))
        defer { dlclose(library) }

        let automationEnabled = unsafeBitCast(try #require(dlsym(library, "_AXSAutomationEnabled")),
                                              to: (@convention(c) () -> Int32).self)
        let setAutomationEnabled = unsafeBitCast(try #require(dlsym(library, "_AXSSetAutomationEnabled")),
                                                 to: (@convention(c) (Int32) -> Void).self)
        let wasEnabled = automationEnabled()
        setAutomationEnabled(1)
        defer { setAutomationEnabled(wasEnabled) }
        #endif

        let size = CGSize(width: 370, height: 600)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
        window.frame = CGRect(origin: .zero, size: size)
        let host = UIHostingController(rootView: view.frame(width: size.width))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        for _ in 0..<8 {
            try await Task.sleep(for: .milliseconds(40))
            window.layoutIfNeeded()
        }
        return leaves(of: Hosted(window: window, view: host.view)[keyPath: root])
    }

    private struct Hosted {
        let window: UIView
        let view: UIView
    }

    private func leaves(of node: NSObject) -> [NSObject] {
        if node.isAccessibilityElement { return [node] }
        var children = node.accessibilityElements?.compactMap { $0 as? NSObject } ?? []
        if children.isEmpty, case let count = node.accessibilityElementCount(), count != NSNotFound, count > 0 {
            children = (0..<count).compactMap { node.accessibilityElement(at: $0) as? NSObject }
        }
        if children.isEmpty, let view = node as? UIView { children = view.subviews }
        return children.flatMap { leaves(of: $0) }
    }
}
#endif
