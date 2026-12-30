#if os(macOS)
import AppKit
import StationDesignKit
import SwiftUI
import Testing
@testable import StationPublicUI

@MainActor
struct HostAccessibilityTests {
    @Test(arguments: ["Calendar", "Total Collected"])
    func aQuickReturnToThePassOpensOnTheTotal(from label: String) async throws {
        let pass = try #require(TodayPass(in: try await openScene(.todayPass).inputs))
        _ = Self.enableAccessibility
        func well(_ shown: Bool) -> some View {
            TodayPassWell(pass: pass, shown: shown)
        }
        let host = NSHostingView(rootView: well(true))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 346, height: 247),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        func button(_ title: String) -> AnyObject? {
            host.layoutSubtreeIfNeeded()
            return descendants(host).first { $0.accessibilityLabel?() == title }
        }
        try await Task.sleep(for: .milliseconds(300))
        let control = try #require(button(label))
        try #require(control.accessibilityPerformPress?() == true)
        try await Task.sleep(for: .milliseconds(300))
        try #require(button("Total Collected") == nil)
        host.rootView = well(false)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(250))
        host.rootView = well(true)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        #expect(button("Total Collected") != nil)
    }

    @Test func expiringAPassDuringOpeningRestoresTheBroadcastLayout() async throws {
        let station = try await openScene(.todayPass)
        let pass = try #require(TodayPass(in: station.inputs))
        let channels = TodayBroadcastChannel.channels(in: station.inputs)
        try #require(!channels.isEmpty)
        let choice = TodayDeckChoice(defaults: nil)
        let navigation = PublicNavigation(todayDeck: choice)
        func deck(_ current: TodayPass?) -> some View {
            TodayBroadcastDeck(channels: channels, battery: nil, pass: current, now: station.inputs.now, choice: choice) {}
                .environment(station).environment(navigation)
        }
        _ = Self.enableAccessibility
        let host = NSHostingView(rootView: deck(pass))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 370, height: 600),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let tab = try #require(descendants(host).first { $0.accessibilityIdentifier?() == "today.interKnotPass" })
        try #require(tab.accessibilityPerformPress?() == true)
        try #require(choice.mode == .pass)
        host.layoutSubtreeIfNeeded()
        host.rootView = deck(nil)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(350))
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.height == TodayDeckLayout.Boxes(.battery, channel: true, battery: false).slab)
    }

    @Test(arguments: [PublicFixtureScene.accountColdStart, .accountOffline, .account])
    func accountExplainsItsAffiliationAndLinksToPrivacy(scene: PublicFixtureScene) async throws {
        let station = try await openScene(scene)
        let board = AccountBoard(station.inputs)
        let content = Group {
            if board.coldStart {
                AccountColdStart(board: board, open: .constant(nil))
            } else {
                AccountContent(liveBoard: board, open: .constant(nil))
            }
        }
        try withAccessibilityElements(of: content.environment(station)) { elements in
            let text = elements.compactMap { node -> String? in
                guard let node = node as? NSObject, node.responds(to: NSSelectorFromString("accessibilityValue"))
                else { return nil }
                return node.value(forKey: "accessibilityValue") as? String
            }
            #expect(text.contains(SettingsBoard.disclaimer))
            let link = try #require(elements.first { $0.accessibilityLabel?() == "Privacy Policy" })
            #expect(link.accessibilityRole?() == .link)
            #expect(link.accessibilityURL?() == SettingsBoard.privacyURL)
        }
    }

    @Test func adjacentEventActionsEachHaveAFullTouchTarget() async throws {
        let station = try await openScene(.eventsAllClaimed)
        let inputs = station.inputs
        let board = station.eventsBoard
        let format = EventsFormat(region: inputs.region)
        let claims = EventsClaimSection(board: board, now: inputs.now, format: format, catalog: inputs.catalog,
                                        remoteArt: false, landing: EventsClaimLanding(), onOpen: { _ in })
            .environment(station)
        let coming = EventsComingCardsSection(coming: board.coming, version: board.version, versionArt: nil,
                                              format: format, catalog: inputs.catalog, companion: inputs.companion,
                                              remoteArt: false, onOpen: { _ in })
        try withAccessibilityElements(of: VStack {
            claims
            coming
        }) { elements in
            let buttons = elements.filter { $0.accessibilityRole?() == .button }
            for title in ["All \(board.claimed.count) events claimed", "Operation Maximum Decibels"] {
                let button = try #require(buttons.first { $0.accessibilityLabel?()?.contains(title) == true })
                let frame = try #require(button.accessibilityFrame?())
                #expect(frame.height >= 44)
            }
        }
    }

    @Test(arguments: [DynamicTypeSize.large, .accessibility3])
    func codexCategoryTabsHaveDistinctFullTouchTargets(size: DynamicTypeSize) async throws {
        let station = try await openScene(.codex)
        let view = CodexScreen().environment(station).environment(PublicNavigation()).environment(\.dynamicTypeSize, size)
        try withAccessibilityElements(of: view) { elements in
            var frames = [CGRect]()
            for category in CodexCategory.allCases {
                let button = try #require(elements.first {
                    $0.accessibilityIdentifier?() == "codex.category." + category.rawValue
                })
                let frame = try #require(button.accessibilityFrame?())
                #expect(frame.width >= 44)
                #expect(frame.height >= 44)
                #expect(frames.allSatisfy { $0.intersection(frame).width <= 0 })
                frames.append(frame)
            }
        }
    }

    private static let enableAccessibility: Void = {
        NSApplication.shared.finishLaunching()
        var role: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(getpid()), kAXRoleAttribute as CFString, &role)
    }()

    private func withAccessibilityElements(of view: some View, check: ([AnyObject]) throws -> Void) rethrows {
        _ = Self.enableAccessibility
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 370, height: 1600),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try withExtendedLifetime(window) { try check(descendants(host)) }
    }

    private func descendants(_ node: AnyObject) -> [AnyObject] {
        let children = node.accessibilityChildren?() ?? []
        return [node] + children.flatMap { descendants($0 as AnyObject) }
    }
}
#endif
