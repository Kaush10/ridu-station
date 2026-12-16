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
        func ring(_ source: PublicWidgetSource, _ content: PublicAccessoryView.Content, at now: Date) -> [String] {
            spoken(PublicAccessoryView(face: PublicWidgetBoard.face(source, at: now), content: content, size: .circular), at: now)
        }
        let noon = america(12, 4, 12, 53)
        #expect(ring(today, .battery, at: noon) == ["Battery 214 of 240"])
        #expect(ring(today, .battery, at: america(12, 4, 16, 0)) == ["Battery full, 240"])
        #expect(ring(uidOnly, .battery, at: noon) == ["Battery, sign in with HoYoLAB"])
        #expect(ring(source(nil), .battery, at: noon) == ["Battery, no Proxy linked"])
        #expect(ring(today, .dailyReset, at: noon) == ["Dailies reset in 16 hours"])
        #expect(ring(today, .dailyReset, at: america(12, 5, 3, 0)) == ["Dailies reset in 1 hour"])
        #expect(ring(today, .dailyReset, at: america(12, 5, 3, 59)) == ["Dailies reset in 1 minute"])
        #expect(ring(today, .doubleDrop, at: noon) == ["Area Patrol double drop, 4 days left"])
        #expect(ring(today, .doubleDrop, at: america(12, 7, 12, 0)) == ["Area Patrol double drop, 1 day left"])
        #expect(ring(source(nil), .doubleDrop, at: noon) == ["No double drop running"])
    }

    @Test func liveActivitiesSayEachFactOnceAndNoneTheyDoNotKnow() async throws {
        let now = america(12, 4, 12, 53)
        let due = PublicLiveActivityPlan.due(try await fixtureSnapshot(.today), at: now)
        let shiyu = PublicLiveActivity.ContentState(
            episode: .init(kind: .endgame, subject: "shiyuDefense", anchor: america(12, 5, 4, 0)),
            content: .endgame(.init(mode: .shiyuDefense, closes: america(12, 5, 4, 0), stars: nil, maxStars: 0, rating: "S",
                                    otherCloses: nil)))
        func card(_ state: PublicLiveActivity.ContentState) -> Set<String> {
            let lines = spoken(PublicLiveActivityCard(parts: .init(state: state, isStale: false)), at: now)
            #expect(Set(lines).count == lines.count)
            return Set(lines)
        }
        #expect(card(due[0]) == ["Near cap", "Full at 3:29 PM", "2:36:00", "to cap", "+1 every 6 min", "214 at 12:53 PM"])
        #expect(card(due[1]) == ["Deadly Assault", "6 of 9 stars", "15:07:00", "left", "Ends Sat 4:00 AM", "Shiyu 6 d 15 h"])
        #expect(card(shiyu) == ["Shiyu Defense", "Best S", "15:07:00", "left", "Ends Sat 4:00 AM"])
    }

    @Test func theDynamicIslandNamesTheActivityItShows() async throws {
        let now = america(12, 4, 12, 53)
        let due = PublicLiveActivityPlan.due(try await fixtureSnapshot(.today), at: now)
        for (state, name) in zip(due, ["Near cap", "Deadly Assault", "Double drop"]) {
            let parts = PublicLiveActivityParts(state: state, isStale: false)
            #expect(spoken(PublicLiveActivityCompact(parts: parts, side: .leading), at: now) == [name])
            #expect(spoken(PublicLiveActivityCompact(parts: parts, side: .minimal), at: now) == [name])
        }
        let drop = PublicLiveActivityCompact(parts: .init(state: due[2], isStale: false), side: .trailing)
        #expect(spoken(drop, at: now) == ["3d 15h"])
        #expect(spoken(drop, at: america(12, 7, 12, 0)) == ["15:59:59"])
        #expect(spoken(PublicLiveActivitySmall(parts: .init(state: due[0], isStale: false)), at: now)
            == ["Near cap, 2:36:00, Full at 3:29 PM"])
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
