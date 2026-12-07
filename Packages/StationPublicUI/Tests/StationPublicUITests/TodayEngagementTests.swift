import Foundation
import StationCore
import StationDesignKit
import SwiftUI
import Testing
@testable import StationPublicUI

struct TodayEngagementTests {
    private func engagement(_ current: Int, lastSeen: Int = 0, scratch: TodayBoard.Engagement.Chore = .todo,
                            video: TodayBoard.Engagement.Chore? = .todo) -> TodayBoard.Engagement {
        .init(current: current, max: 400, lastSeen: lastSeen, scratch: scratch, video: video)
    }

    private func plan(_ from: Int, _ to: Int, reduceMotion: Bool = false) throws -> TodayEngagementPlan {
        try #require(TodayEngagementPlan(from: from, to: to, max: 400, reduceMotion: reduceMotion))
    }

    private func times(of cue: TodayEngagementPlan.Cue, in plan: TodayEngagementPlan) -> [TimeInterval] {
        plan.moments.filter { $0.cue == cue }.map(\.time)
    }

    private func isNear(_ time: TimeInterval?, _ expected: TimeInterval) -> Bool {
        time.map { abs($0 - expected) < 0.004 } ?? false
    }

    @Test func checkpointsLightEveryHundred() {
        let lit = [0, 99, 100, 140, 300, 399, 400].map { engagement(400).checkpointsLit(at: $0) }

        #expect(lit == [0, 0, 1, 1, 3, 3, 4])
        #expect((1...4).map { TodayEngagementGeometry.value(ofCheckpoint: $0, max: 400) } == [100, 200, 300, 400])
    }

    @Test func theFillRunsFromTheFirstCheckpointToTheLast() {
        let bar = TodayEngagementGeometry(barWidth: 296)

        #expect((1...4).map { bar.x(ofCheckpoint: $0) } == [113, 166, 219, 272])
        let ends = [0.0, 99, 100, 140, 300, 400, 438].map { 113 + bar.fillWidth($0, max: 400) }
        for (end, expected) in zip(ends, [113, 113, 113, 134.2, 219, 272, 272] as [CGFloat]) {
            #expect(abs(end - expected) < 0.001)
        }
    }

    @Test func theRimShowsOnlyBetweenCheckpoints() {
        let bar = TodayEngagementGeometry(barWidth: 296)

        #expect([60.0, 100, 104, 140, 300, 400].map { bar.showsRim($0, max: 400) }
            == [false, false, false, true, false, false])
    }

    @Test func aRiseStopsAtEachCheckpointItPasses() throws {
        let rise = try plan(60, 320)

        #expect(rise.legs.map(\.curve) == [.arc, .step, .step, .land])
        #expect(rise.legs.map(\.from) == [60, 100, 200, 300])
        #expect(rise.legs.map(\.to) == [100, 200, 300, 320])
        // The approved motion page's own timings for 60 → 320.
        for (leg, start) in zip(rise.legs, [0.18, 0.545, 0.867, 1.19]) {
            #expect(isNear(leg.start, start))
        }
        for (checkpoint, reach) in [(1, 0.425), (2, 0.747), (3, 1.07)] {
            #expect(isNear(times(of: .reach(checkpoint), in: rise).first, reach))
            #expect(isNear(times(of: .squash(checkpoint), in: rise).first, reach - 0.07))
        }
        #expect(times(of: .reach(4), in: rise).isEmpty)
        #expect(times(of: .finish, in: rise).isEmpty)
    }

    @Test func aRiseWithNothingBetweenLandsStraightAway() throws {
        #expect(try plan(0, 60).legs.map(\.curve) == [.land])
        #expect(try plan(210, 300).legs.map(\.to) == [300])
        #expect(isNear(times(of: .reach(3), in: try plan(210, 300)).first, 0.409))
        #expect(TodayEngagementPlan(from: 140, to: 140, max: 400, reduceMotion: false) == nil)
        #expect(TodayEngagementPlan(from: 140, to: 60, max: 400, reduceMotion: false) == nil)
    }

    @Test func theFullBarFlourishesAfterItsLastCheckpoint() throws {
        let rise = try plan(260, 400)

        #expect(rise.legs.map(\.curve) == [.step, .land])
        #expect(isNear(times(of: .reach(4), in: rise).first, 0.731))
        #expect(isNear(times(of: .finish, in: rise).first, 0.951))
    }

    @Test func theCountOnlyClimbsAndEndsOnTheValue() throws {
        for rise in [try plan(0, 140), try plan(60, 320), try plan(260, 400), try plan(0, 400, reduceMotion: true)] {
            let counts = rise.moments.compactMap { moment -> Int? in
                if case .count(let count) = moment.cue { count } else { nil }
            }
            #expect(counts == counts.sorted())
            #expect(Set(counts).count == counts.count)
            #expect(counts.last == rise.legs.last?.to)
        }
    }

    @Test func reduceMotionFillsOnceWithoutSquashing() throws {
        let rise = try plan(60, 400, reduceMotion: true)

        #expect(rise.legs == [.init(curve: .reduced, from: 60, to: 400, start: 0.05)])
        let reaches = (1...4).compactMap { times(of: .reach($0), in: rise).first }
        #expect(reaches.count == 4)
        #expect(reaches == reaches.sorted())
        #expect(reaches.allSatisfy { $0 > 0.05 && $0 <= 0.35 })
        #expect((1...4).allSatisfy { times(of: .squash($0), in: rise).isEmpty })
        #expect(isNear(times(of: .finish, in: rise).first, (reaches.last ?? 0) + 0.05))
    }

    @Test func theLegSpringsMatchTheirTokens() throws {
        let legs: [(TodayEngagementPlan.Curve, Animation)] = [
            (.arc, PublicMotion.engageArc), (.step, PublicMotion.engageStep), (.land, PublicMotion.engageLand),
        ]
        for (curve, token) in legs {
            let spring = try #require(curve.spring)
            #expect(token == .spring(response: spring.response, dampingFraction: spring.damping))
        }
        #expect(PublicMotion.engageReduced == .easeInOut(duration: TodayEngagementPlan.reducedDuration))
    }

    @Test func aRiseStartsFromWhatIsOnScreen() {
        let start = TodayEngagementPlan.start

        // First rise of this bar: where the store left it.
        #expect(start(0, nil, engagement(140, lastSeen: 60)) == 60)
        // More lands after a rise to 140, or partway through it.
        #expect(start(140, 140, engagement(220, lastSeen: 140)) == 140)
        #expect(start(117, 140, engagement(220, lastSeen: 140)) == 117)
        // A new game day, read below or above the last rise.
        #expect(start(400, 400, engagement(60, lastSeen: 0)) == 0)
        #expect(start(60, 60, engagement(140, lastSeen: 0)) == 0)
    }

    @Test func theStackListsScratchOverVideoStore() {
        let rows = TodayEngagementChore.rows(of: engagement(0, scratch: .done, video: .collect))

        #expect(rows.map(\.name) == ["Scratch", "Video"])
        #expect(rows.map(\.state) == [.done, .collect])
        #expect(rows.map(\.top) == [5, 22])
        for chore in [TodayBoard.Engagement.Chore.todo, .done, .collect] {
            #expect(TodayEngagementChore.rows(of: engagement(0, scratch: chore, video: chore)).map(\.state) == [chore, chore])
        }

        let alone = TodayEngagementChore.rows(of: engagement(0, video: nil))
        #expect(alone.map(\.name) == ["Scratch"])
        #expect(alone.map(\.top) == [13])
    }

    @Test func theRowSpeaksAsOneSentence() {
        #expect(TodayEngagementChore.label(of: engagement(140, scratch: .done, video: .collect))
            == "Engagement 140 of 400, 1 of 4 checkpoints. Scratch done. Video Store revenue ready.")
        #expect(TodayEngagementChore.label(of: engagement(0, video: nil))
            == "Engagement 0 of 400, 0 of 4 checkpoints. Scratch to do.")
    }

    @Test func recordingARiseStopsItReplaying() async throws {
        let station = try await openScene(.today)
        let before = try #require(TodayBoard(station.inputs).engagement)
        #expect(before.lastSeen < before.current)

        await station.recordEngagementPresented(before.current)

        let after = try #require(TodayBoard(station.inputs).engagement)
        #expect(after.lastSeen == before.current)
        #expect(TodayEngagementPlan(from: after.lastSeen, to: after.current, max: after.max, reduceMotion: false) == nil)
    }
}
