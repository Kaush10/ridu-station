#if os(macOS)
import AppKit
import StationCore
import StationPublicUI
import SwiftUI
import Testing
import WidgetKit
@testable import StationPublicWidgets

@MainActor
struct WidgetAccessibilityTests {
    @Test func eachLockScreenRingIsOneElementThatSaysWhatItShows() async throws {
        let today = source(try await fixtureSnapshot(.today))
        var archive = PublicArchive()
        archive.profiles.upsert(GameRole(uid: GameUID(rawValue: "1000000042")!, region: .america, nickname: "Proxy", level: 60),
                                linkedAccount: nil)
        let uidOnly = source(PublicWidgetSnapshot(archive: archive, facts: PublicWidgetFacts(feed: nil, checkIn: nil, gate: .open)))
        let now = america(12, 4, 12, 53)
        func ring(_ source: PublicWidgetSource) -> [String] {
            spoken(PublicWidgetFaceView(kind: .station, face: PublicWidgetBoard.face(source, at: now), size: .circular), at: now)
        }
        #expect(ring(today).first?.hasPrefix("Battery 214/240") == true)
        #expect(ring(uidOnly) == ["Sign in"])
        #expect(ring(source(nil)) == ["Sign in"])
    }

    @Test func theDynamicIslandNamesBothActivities() async throws {
        let now = america(12, 4, 12, 53)
        let due = PublicLiveActivityPlan.due(try await fixtureSnapshot(.today), at: now)
        for (state, name) in zip(due, ["Battery 214", "Deadly Assault 6/9"]) {
            let parts = PublicLiveActivityParts(state: state, isStale: false)
            #expect(spoken(PublicLiveActivityCompact(parts: parts, side: .leading), at: now) == [name])
        }
    }

    private static let enableAccessibility: Void = {
        NSApplication.shared.finishLaunching()
        var role: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(getpid()), kAXRoleAttribute as CFString, &role)
    }()

    /// What VoiceOver reads in a view, in order: the label of each element, or the text of one that has no label.
    private func spoken(_ view: some View, at now: Date) -> [String] {
        _ = Self.enableAccessibility
        let host = NSHostingView(rootView: view.environment(\.publicFrozenClock, now).frame(width: 364, height: 170))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 364, height: 170),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        func descendants(_ node: AnyObject) -> [AnyObject] {
            (node.accessibilityChildren?() ?? []).flatMap { [$0 as AnyObject] + descendants($0 as AnyObject) }
        }
        return withExtendedLifetime(window) {
            descendants(host).compactMap { node in
                if let label = node.accessibilityLabel?(), !label.isEmpty { return label }
                guard let node = node as? NSObject, node.responds(to: NSSelectorFromString("accessibilityValue")) else { return nil }
                return node.value(forKey: "accessibilityValue") as? String
            }
        }
    }
}
#endif
