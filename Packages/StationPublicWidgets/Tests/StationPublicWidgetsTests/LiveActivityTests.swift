import Foundation
import StationCore
import StationPublicUI
import Testing
@testable import StationPublicWidgets

struct LiveActivityTests {
    typealias Sync = PublicLiveActivitySync

    @Test func whatIsDueFollowsTheBatteryEndgameAndDropWindows() async throws {
        let snapshot = try await fixtureSnapshot(.today)

        #expect(PublicLiveActivityPlan.due(snapshot, at: america(12, 4, 9, 41)).map(\.content.kind) == [.endgame])
        #expect(PublicLiveActivityPlan.due(snapshot, at: america(12, 4, 11, 28)).map(\.content.kind) == [.endgame])
        let atLead = PublicLiveActivityPlan.due(snapshot, at: america(12, 4, 11, 29))
        #expect(atLead.map(\.content.kind) == [.battery, .endgame])
        #expect(PublicLiveActivityPlan.due(snapshot, at: america(12, 5, 4, 0)).isEmpty)
    }

    @Test func endgameStartsStrictlyInsideTheLastDayAndStopsAtClose() async throws {
        let snapshot = try await fixtureSnapshot(.today)
        let edge = america(12, 4, 4, 0)
        #expect(PublicLiveActivityPlan.due(snapshot, at: edge, batteryOn: false).isEmpty)
        let first = PublicLiveActivityPlan.due(snapshot, at: edge.addingTimeInterval(1), batteryOn: false)
        #expect(first.map(\.content.kind) == [.endgame])
        #expect(PublicLiveActivityPlan.due(snapshot, at: america(12, 5, 4, 0), batteryOn: false).isEmpty)
    }

    @Test func signedOutWidgetsKeepTheirEstimateWithoutAccountLiveActivities() async throws {
        let services = try PublicFixture.services(for: .today)
        let station = PublicStation(services: services)
        await station.start()
        await station.publishWidgetFacts()
        let before = try #require(PublicWidgetSnapshot.read(from: services.storeFolder))
        let now = america(12, 4, 12, 53)
        #expect(PublicLiveActivityPlan.due(before, at: now).map(\.content.kind) == [.battery, .endgame])

        await station.signOut()
        await station.publishWidgetFacts()
        let after = try #require(PublicWidgetSnapshot.read(from: services.storeFolder))
        #expect(PublicWidgetBoard.face(source(after), at: now).battery.current == 214)
        #expect(PublicLiveActivityPlan.due(after, at: now).map(\.content.kind) == [])
    }

    @Test func guestCannotStartAnActivityFromAnActiveBonus() async throws {
        let snapshot = try await fixtureSnapshot(.todayColdStart)
        #expect(snapshot.selected == nil)

        let due = PublicLiveActivityPlan.due(snapshot, at: america(12, 4, 9, 41))
        #expect(due.map(\.content.kind) == [])
    }

    @Test func eachActivityCarriesItsClockAndGoesStaleWhenItRunsOut() async throws {
        let due = PublicLiveActivityPlan.due(try await fixtureSnapshot(.today), at: america(12, 4, 12, 53))

        #expect(due[0].content.staleDate == america(12, 4, 15, 29))
        #expect(due[0].episode == .init(kind: .battery, subject: "1000000042", anchor: america(12, 4, 15, 29)))
        guard case .battery(let battery) = due[0].content else { return }
        #expect(battery.emptyAt == america(12, 4, 15, 29).addingTimeInterval(-240 * 360))

        #expect(battery.bonus?.name == "Area Patrol")
        #expect(battery.bonus?.ends == america(12, 8, 3, 59, 59))
        guard case .endgame(let endgame) = due[1].content else { Issue.record("Missing endgame"); return }
        #expect(endgame.stars == 6)
        #expect(endgame.score == 14_920)
        #expect(due[1].content.staleDate == america(12, 5, 4, 0))
        #expect(PublicLiveActivityParts(state: due[0], isStale: true).value == "240")
    }

    @Test func aBonusEndingBeforeCapExpiresWithoutFillingTheBatteryOrChangingTheEpisode() {
        let initial = battery(value: 214)
        guard case .battery(var charge) = initial.content else { Issue.record("Missing battery"); return }
        let edge = charge.valueAt.addingTimeInterval(360)
        charge.bonus = .init(name: "Cleanup", ends: edge)
        let state = PublicLiveActivity.ContentState(episode: initial.episode, content: .battery(charge))
        #expect(state.content.staleDate == edge)
        let expired = PublicLiveActivityParts(state: state, isStale: true, date: edge)
        #expect(expired.value == "215")
        #expect(!expired.isCapped)
        #expect(PublicLiveActivityParts(state: state, isStale: true, date: charge.fullAt).isCapped)
        #expect(state.episode.isSameRun(as: initial.episode))
    }

    @Test func bonusSwitchKeepsBatteryEpisodeAndEndgameHasItsOwnSwitch() async throws {
        let snapshot = try await fixtureSnapshot(.today)
        let now = america(12, 4, 12, 53)
        let due = PublicLiveActivityPlan.due(snapshot, at: now)
        let plain = PublicLiveActivityPlan.due(snapshot, at: now, endgameOn: false, bonusOn: false)
        #expect(plain.map(\.episode) == [due[0].episode])
        guard case .battery(let battery) = plain.first?.content else { Issue.record("Missing battery"); return }
        #expect(battery.bonus == nil)
        #expect(PublicLiveActivityPlan.due(snapshot, at: now, batteryOn: false) == [due[1]])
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

    @Test func cancellationWhileEndingDoesNotStartOrDismissEitherRun() async throws {
        let charge = battery(value: 214)
        let queue = LiveActivitySyncQueue()
        var saved = Sync.Memory(started: charge.episode)
        var running = [Sync.Running(id: "a1", kind: .battery)]
        var performed: [Sync.Step] = []
        var ending: CheckedContinuation<Void, Never>?
        let change = Sync.decide(due: [endgame, charge], running: running, memory: saved, isOn: true)
        let task = Task.immediate { @MainActor in
            await queue.run {
                await change.apply(previous: saved, save: { saved = $0 }) { step in
                    performed.append(step)
                    if case .end = step {
                        await withCheckedContinuation { ending = $0 }
                        running = []
                    }
                    return true
                }
            }
        }
        let resume = try #require(ending)
        task.cancel()
        let next = Task.immediate { @MainActor in
            await queue.run {
                let decision = Sync.decide(due: [charge], running: running, memory: saved, isOn: true)
                performed += decision.steps
            }
        }
        resume.resume()
        await task.value
        await next.value
        #expect(performed == [.end(id: "a1"), .start(charge)])
        #expect(saved == .init())
    }

    @Test func aSwipeAfterACancelledRefreshDismissesTheUpdatedRun() async {
        let spent = battery(value: 200, fullAt: america(12, 4, 17, 0))
        var saved = Sync.Memory(started: battery(value: 214).episode)
        let change = Sync.decide(due: [spent], running: [.init(id: "a1", kind: .battery)],
                                 memory: saved, isOn: true)
        let task = Task.immediate { @MainActor in
            await change.apply(previous: saved, save: { saved = $0 }) { step in
                #expect(step == .update(id: "a1", spent))
                await Task.yield()
                return true
            }
        }
        task.cancel()
        await task.value
        let swiped = Sync.decide(due: [spent], running: [], memory: saved, isOn: true)
        #expect(swiped.steps.isEmpty)
        #expect(swiped.memory.dismissed == [spent.episode])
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
              content: .endgame(.init(mode: .deadlyAssault, closes: america(12, 5, 4, 0), stars: 6, maxStars: 9, rating: nil)))
    }
}
