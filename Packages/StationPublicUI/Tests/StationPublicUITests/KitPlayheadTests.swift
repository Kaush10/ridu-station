import CoreGraphics
import Foundation
import Testing
@testable import StationPublicUI

struct KitPlayheadTests {
    private func item(_ id: String, _ start: Double, _ end: Double, _ kind: PlayheadItem.Kind = .bar(.upcoming),
                      caption: PlayheadCaption? = nil) -> PlayheadItem {
        PlayheadItem(id: id, start: Date(timeIntervalSince1970: start), end: Date(timeIntervalSince1970: end), kind: kind, caption: caption)
    }

    @Test func packingPutsEachItemOnTheFirstRowItFits() {
        let lane = PlayheadLane.packed(id: "events", kicker: "Events",
                                       items: [item("a", 0, 10), item("b", 5, 15), item("c", 10, 20), item("d", 16, 30)])
        #expect(lane.rows.map { $0.map(\.id) } == [["a", "c"], ["b", "d"]])
    }

    @Test func timeMapsLinearlyBetweenTheInsets() {
        let lanes = [PlayheadLane(id: "x", kicker: "X", rows: [[item("a", 20, 50), item("b", -30, 200)]])]
        let layout = PlayheadLayout(lanes: lanes, domain: Date(timeIntervalSince1970: 0)...Date(timeIntervalSince1970: 100),
                                    now: Date(timeIntervalSince1970: 25), width: 124)
        #expect(layout.nowX == 37)
        #expect(layout.items[0].rect == CGRect(x: 33, y: 54, width: 28, height: 10))
        #expect(layout.items[1].rect == CGRect(x: 13, y: 54, width: 98, height: 10))
    }

    @Test func captionsStartClearOfTheNowLineOrAtTheirItem() {
        let lanes = [PlayheadLane(id: "x", kicker: "X", rows: [
            [item("past", 0, 40, caption: PlayheadCaption("Started")), item("later", 60, 90, caption: PlayheadCaption("Later"))],
        ])]
        let layout = PlayheadLayout(lanes: lanes, domain: Date(timeIntervalSince1970: 0)...Date(timeIntervalSince1970: 100),
                                    now: Date(timeIntervalSince1970: 25), width: 124)
        #expect(layout.items[0].captionOrigin == CGPoint(x: 47, y: 54))
        #expect(layout.items[1].captionOrigin == CGPoint(x: 75, y: 54))
    }

    @Test func innerWordsStartPastTheNowLineAndStayInsideTheirItem() {
        let rect = CGRect(x: 12, y: 0, width: 100, height: 22)
        #expect(PlayheadLayout.textX(in: rect, textWidth: 40, nowX: 34) == 42)
        #expect(PlayheadLayout.textX(in: rect, textWidth: 40, nowX: 0) == 21)
        #expect(PlayheadLayout.textX(in: rect, textWidth: 40, nowX: 90) == 68)
    }

    @Test func eventsTimelineKeepsPaperRhythm() {
        let layout = PlayheadLayout(lanes: PublicKitSamples.timelineLanes, domain: PublicKitSamples.timelineDomain,
                                    now: PublicKitSamples.timelineNow, width: 370)
        #expect(layout.kickers.map(\.y) == [36, 138, 204, 276, 368])
        #expect(Set(layout.items.map(\.rect.minY)) == [74, 114, 176, 242, 294, 326, 386, 414, 442])
        #expect(layout.items.first { $0.item.id == "da-1" }?.captionOrigin?.y == 54)
        #expect(layout.items.first { $0.item.id == "shiyu-1" }?.captionOrigin?.y == 94)
        #expect(layout.height == 470)
    }

    @Test func aCapsuleKeepsTheLeadingWordsThatFit() {
        let width = { (words: String) in CGFloat(words.count) * 6 }
        #expect(PlayheadLayout.fitted("All-New Program", room: 100, width: width) == "All-New Program")
        #expect(PlayheadLayout.fitted("All-New Program", room: 60, width: width) == "All-New")
        #expect(PlayheadLayout.fitted("Maximum Decibels · Starbound Rendezvous", room: 150, width: width) == "Maximum Decibels")
        #expect(PlayheadLayout.fitted("All-New Program", room: 20, width: width) == "All-New")
    }
}
