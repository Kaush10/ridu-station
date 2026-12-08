#if os(macOS)
import AppKit
import StationDesignKit
import SwiftUI
import Testing
@testable import StationPublicUI

@MainActor
struct HostAccessibilityTests {
    @Test(arguments: [PublicFixtureScene.accountColdStart, .accountOffline, .account])
    func accountExplainsItsAffiliationAndLinksToPrivacy(scene: PublicFixtureScene) async throws {
        let station = try await openScene(scene)
        let board = AccountBoard(station.inputs)
        let content = Group {
            if board.coldStart {
                AccountColdStart(board: board, open: .constant(nil))
            } else {
                AccountContent(board: board, open: .constant(nil))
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

    @Test(arguments: [true, false])
    func defaultRedeemActionHonorsAvailability(enabled: Bool) throws {
        var commits = 0
        let key = EventsHoldToRedeemKey(title: "Hold to redeem", progress: .constant(0), enabled: enabled) {
            commits += 1
        }
        try withAccessibilityElements(of: key) { elements in
            let button = try #require(elements.first { $0.accessibilityLabel?() == "Hold to redeem" })
            #expect(button.accessibilityRole?() == .button)
            _ = button.accessibilityPerformPress?()
            #expect(commits == (enabled ? 1 : 0))
        }
    }

    @Test func adjacentEventActionsEachHaveAFullTouchTarget() async throws {
        let inputs = try await openScene(.eventsAllClaimed).inputs
        let board = EventsBoard(inputs)
        let format = EventsFormat(region: inputs.region)
        let next = EventsAllCaughtUpSlab(board: board, now: inputs.now, format: format, companion: inputs.companion,
                                         remoteArt: false, onSelectNextUp: { _ in }, onShowClaimed: {})
        let coming = EventsComingCardsSection(coming: board.coming, version: board.version, versionArt: nil,
                                              format: format, catalog: inputs.catalog, companion: inputs.companion,
                                              remoteArt: false, onOpen: { _ in })
        try withAccessibilityElements(of: VStack {
            next
            coming
        }) { elements in
            let buttons = elements.filter { $0.accessibilityRole?() == .button }
            for title in [try #require(board.nextUp.first?.title), "Operation Maximum Decibels"] {
                let button = try #require(buttons.first { $0.accessibilityLabel?()?.contains(title) == true })
                let frame = try #require(button.accessibilityFrame?())
                #expect(frame.height >= 44)
            }
        }
    }

    @Test(arguments: [DynamicTypeSize.large, .accessibility3])
    func codexElementsHaveDistinctFullTouchTargets(size: DynamicTypeSize) async throws {
        let station = try await openScene(.codex)
        let view = CodexScreen().environment(station).environment(PublicNavigation()).environment(\.dynamicTypeSize, size)
        try withAccessibilityElements(of: view) { elements in
            var frames = [CGRect]()
            for id in ["physical", "fire", "ice", "electric", "ether"] {
                let button = try #require(elements.first {
                    $0.accessibilityIdentifier?()?.lowercased() == "codex.element." + id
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
        func descendants(_ node: AnyObject) -> [AnyObject] {
            let children = node.accessibilityChildren?() ?? []
            return [node] + children.flatMap { descendants($0 as AnyObject) }
        }
        try withExtendedLifetime(window) { try check(descendants(host)) }
    }
}
#endif
