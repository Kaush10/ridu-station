import Foundation
import StationCore
import StationPublicUI
import Testing
@testable import StationPublicWidgets

struct LiveActivityTests {
    typealias Sync = PublicLiveActivitySync

    @Test func batteryBarClipKeepsAllSegmentsAndGaps() {
        let bounds = CGRect(x: 10, y: 20, width: 189, height: 7)
        let clip = LiveBar.SegmentClip()
        let path = clip.path(in: bounds)

        #expect(path.boundingRect == bounds)
        for column in 0..<24 {
            let left = bounds.minX + CGFloat(column) * 8
            #expect(path.contains(CGPoint(x: left + 2.5, y: bounds.midY)))
            #expect(!path.contains(CGPoint(x: left + 6.5, y: bounds.midY)))
            #expect(!path.contains(CGPoint(x: left + 0.1, y: bounds.minY + 0.1)))
        }
        #expect(clip.path(in: CGRect(x: 0, y: 0, width: 69, height: 7)).isEmpty)
    }

    @Test func whatIsDueFollowsTheBatteryEndgameAndDropWindows() async throws {
        let snapshot = try await fixtureSnapshot(.today)

        #expect(PublicLiveActivityPlan.due(snapshot, at: america(12, 4, 9, 41)).map(\.content.kind) == [.endgame, .doubleDrop])
        #expect(PublicLiveActivityPlan.due(snapshot, at: america(12, 4, 11, 28)).map(\.content.kind) == [.endgame, .doubleDrop])
        let atLead = PublicLiveActivityPlan.due(snapshot, at: america(12, 4, 11, 29))
        #expect(atLead.map(\.content.kind) == [.battery, .endgame, .doubleDrop])
        #expect(PublicLiveActivityPlan.due(snapshot, at: america(12, 5, 4, 0)).map(\.content.kind) == [.battery, .doubleDrop])
    }

    @Test func signedOutWidgetsKeepTheirEstimateWithoutAccountLiveActivities() async throws {
        let services = try PublicFixture.services(for: .today)
        let station = PublicStation(services: services)
        await station.start()
        await station.publishWidgetFacts()
        let before = try #require(PublicWidgetSnapshot.read(from: services.storeFolder))
        let now = america(12, 4, 12, 53)
        #expect(PublicLiveActivityPlan.due(before, at: now).map(\.content.kind) == [.battery, .endgame, .doubleDrop])

        await station.signOut()
        await station.publishWidgetFacts()
        let after = try #require(PublicWidgetSnapshot.read(from: services.storeFolder))
        #expect(PublicWidgetBoard.face(source(after), at: now).battery.current == 214)
        #expect(PublicLiveActivityPlan.due(after, at: now).map(\.content.kind) == [.doubleDrop])
    }

    @Test func guestSnapshotSchedulesActiveDoubleDropLiveActivityWithoutASelectedProfile() async throws {
        let snapshot = try await fixtureSnapshot(.todayColdStart)
        #expect(snapshot.selected == nil)

        let due = PublicLiveActivityPlan.due(snapshot, at: america(12, 4, 9, 41))
        #expect(due.map(\.content.kind) == [.doubleDrop])
        #expect(due.first?.content == .doubleDrop(.init(kind: .areaPatrol, starts: america(12, 1, 4, 0),
                                                        ends: america(12, 8, 3, 59, 59), days: 7, elapsedDays: 3)))
    }

    @Test func eachActivityCarriesItsClockAndGoesStaleWhenItRunsOut() async throws {
        let due = PublicLiveActivityPlan.due(try await fixtureSnapshot(.today), at: america(12, 4, 12, 53))

        #expect(due[0].content == .battery(.init(max: 240, fullAt: america(12, 4, 15, 29), value: 214,
                                                valueAt: america(12, 4, 12, 53), isEstimate: false)))
        #expect(due[0].content.staleDate == america(12, 4, 15, 29))
        #expect(due[0].episode == .init(kind: .battery, subject: "1000000042", anchor: america(12, 4, 15, 29)))
        guard case .battery(let battery) = due[0].content else { return }
        #expect(battery.emptyAt == america(12, 4, 15, 29).addingTimeInterval(-240 * 360))

        #expect(due[1].content == .endgame(.init(mode: .deadlyAssault, closes: america(12, 5, 4, 0), stars: 6, maxStars: 9,
                                                 rating: nil, otherCloses: america(12, 11, 3, 59, 59))))
        #expect(due[1].content.staleDate == america(12, 5, 4, 0))
        #expect(due[2].content == .doubleDrop(.init(kind: .areaPatrol, starts: america(12, 1, 4, 0), ends: america(12, 8, 3, 59, 59),
                                                    days: 7, elapsedDays: 3)))
    }

    @Test func aCappedActivityReadsAsCappedOnceStale() async throws {
        let due = PublicLiveActivityPlan.due(try await fixtureSnapshot(.today), at: america(12, 4, 12, 53))
        #expect(!PublicLiveActivityParts(state: due[0], isStale: false).isCapped)
        #expect(PublicLiveActivityParts(state: due[0], isStale: true).isCapped)
        #expect(PublicLiveActivityParts(state: due[0], isStale: true).title == "Battery is full")
        #expect(PublicLiveActivityParts(state: due[0], isStale: false).title == "Full at 3:29 PM")
        #expect(PublicLiveActivityParts(state: due[1], isStale: false).title == "6 of 9 stars")
    }

    @Test func theWatchSmartStackShowsTheCountdownThenTheCap() async throws {
        let due = PublicLiveActivityPlan.due(try await fixtureSnapshot(.today), at: america(12, 4, 12, 53))

        #expect(PublicLiveActivityParts(state: due[0], isStale: false).smallFigure
                == .countdown(from: america(12, 4, 12, 53), to: america(12, 4, 15, 29)))
        #expect(PublicLiveActivityParts(state: due[0], isStale: true).smallFigure == .value("240"))
        #expect(PublicLiveActivityParts(state: due[1], isStale: false).smallFigure
                == .countdown(from: nil, to: america(12, 5, 4, 0)))
        #expect(PublicLiveActivityParts(state: due[2], isStale: false).smallFigure
                == .countdown(from: nil, to: america(12, 8, 3, 59, 59)))
    }

    @Test func aLaterReadIsTheSameRunAndASpendIsANewOne() {
        let run = PublicLiveActivity.Episode(kind: .battery, subject: "1000000042", anchor: america(12, 4, 15, 29))
        #expect(run.isSameRun(as: .init(kind: .battery, subject: "1000000042", anchor: america(12, 4, 15, 59))))
        #expect(!run.isSameRun(as: .init(kind: .battery, subject: "1000000042", anchor: america(12, 4, 16, 0))))
        #expect(!run.isSameRun(as: .init(kind: .battery, subject: "1500000077", anchor: america(12, 4, 15, 29))))
    }

    @Test func theBestDueRunStartsThenUpdatesInPlace() {
        let first = Sync.decide(due: [battery(value: 214), endgame], running: [], memory: .init(), isOn: true)
        #expect(first.steps == [.start(battery(value: 214))])
        #expect(first.memory == .init(started: battery(value: 214).episode))

        let later = Sync.decide(due: [battery(value: 230), endgame], running: [.init(id: "a1", kind: .battery)],
                                memory: first.memory, isOn: true)
        #expect(later.steps == [.update(id: "a1", battery(value: 230))])
        #expect(later.memory == first.memory)
    }

    @Test func aSwipedRunStaysAwayAndTheNextDueOneShows() {
        let swiped = Sync.decide(due: [battery(value: 230), endgame], running: [],
                                 memory: .init(started: battery(value: 214).episode), isOn: true)
        #expect(swiped.steps == [.start(endgame)])
        #expect(swiped.memory == .init(started: endgame.episode, dismissed: [battery(value: 214).episode]))

        let still = Sync.decide(due: [battery(value: 240), endgame], running: [.init(id: "e1", kind: .endgame)],
                                memory: swiped.memory, isOn: true)
        #expect(still.steps == [.update(id: "e1", endgame)])

        let spent = battery(value: 200, fullAt: america(12, 4, 17, 0))
        let newRun = Sync.decide(due: [spent, endgame], running: [.init(id: "e1", kind: .endgame)],
                                 memory: still.memory, isOn: true)
        #expect(newRun.steps == [.end(id: "e1"), .start(spent)])
        #expect(newRun.memory == .init(started: spent.episode))
    }

    @Test func theSwitchOffEndsEverythingAndOnStartsAfresh() {
        let off = Sync.decide(due: [battery(value: 214)], running: [.init(id: "a1", kind: .battery)],
                              memory: .init(started: battery(value: 214).episode, dismissed: [endgame.episode]), isOn: false)
        #expect(off.steps == [.end(id: "a1")])
        #expect(off.memory == .init())

        let on = Sync.decide(due: [battery(value: 214)], running: [], memory: off.memory, isOn: true)
        #expect(on.steps == [.start(battery(value: 214))])
    }

    @Test func nothingDueEndsWhatRunsAndOnlyOneEverRuns() {
        let idle = Sync.decide(due: [], running: [.init(id: "a1", kind: .battery)],
                               memory: .init(started: battery(value: 214).episode), isOn: true)
        #expect(idle.steps == [.end(id: "a1")])
        #expect(idle.memory == .init())

        let crowded = Sync.decide(due: [endgame], running: [.init(id: "a1", kind: .battery), .init(id: "e1", kind: .endgame)],
                                  memory: .init(started: endgame.episode), isOn: true)
        #expect(crowded.steps == [.end(id: "a1"), .update(id: "e1", endgame)])
    }

    private func battery(value: Int, fullAt: Date = america(12, 4, 15, 29)) -> PublicLiveActivity.ContentState {
        .init(episode: .init(kind: .battery, subject: "1000000042", anchor: fullAt),
              content: .battery(.init(max: 240, fullAt: fullAt, value: value, valueAt: america(12, 4, 12, 53), isEstimate: false)))
    }

    private var endgame: PublicLiveActivity.ContentState {
        .init(episode: .init(kind: .endgame, subject: "deadlyAssault", anchor: america(12, 5, 4, 0)),
              content: .endgame(.init(mode: .deadlyAssault, closes: america(12, 5, 4, 0), stars: 6, maxStars: 9, rating: nil,
                                      otherCloses: nil)))
    }
}
