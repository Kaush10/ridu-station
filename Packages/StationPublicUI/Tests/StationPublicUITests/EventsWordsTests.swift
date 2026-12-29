import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct EventsWordsTests {
    let format = EventsFormat(region: .america)

    func board(_ scene: PublicFixtureScene) async throws -> (EventsBoard, Date) {
        let station = try await openScene(scene)
        return (EventsBoard(station.inputs), station.inputs.now)
    }

    func countdown(_ interval: TimeInterval) -> String {
        EventsFormat.countdown(interval).map { "\($0.value)\($0.unit)" }.joined(separator: " ")
    }

    @Test func theBarReadsEachBoardsLCD() async throws {
        var lines: [String] = []
        for scene in [PublicFixtureScene.events, .eventsAllClaimed, .eventsUrgent, .eventsOffWeek] {
            let (board, now) = try await board(scene)
            lines.append(format.readout(board, now: now))
        }
        #expect(lines == ["v3.4 · 35D · 4 TO CLAIM", "v3.4 · 34D · ALL CLAIMED", "4 TO CLAIM · 1 ENDS 17H",
                          "v3.4 · 27D · 4 TO CLAIM"])
    }

    @Test func theHeadReadsTheNextDeadlineAndTheThreeAfter() async throws {
        let (board, now) = try await board(.events)
        let version = try #require(board.version)
        #expect(EventsFormat.versionKicker(version) == "VERSION 3.4 · 35 DAYS LEFT")
        #expect(version.name == "The Finality of the Day")

        let next = try #require(board.deadlines.first)
        #expect(countdown(next.at.timeIntervalSince(now)) == "18h 19m")
        #expect(next.isUrgent)
        #expect(EventsFormat.deadlineTitle(next) == "Deadly Assault closes")
        #expect(format.deadlineWhen(next.at) == "Sat Dec 5 · 4:00 AM")

        let later = board.deadlines.dropFirst().prefix(3)
        #expect(later.map(EventsFormat.deadlineTitle) == ["Weekly reset", "Area Patrol 2× ends", "All-New Program ends"])
        #expect(later.map { format.weekdayTime($0.at) } == ["Mon 4:00 AM", "Tue 3:59 AM", "Wed 2:59 AM"])
        #expect(later.map { countdown($0.at.timeIntervalSince(now)) } == ["2d 18h", "3d 18h", "4d 17h"])
    }

    @Test func claimRowsReadTheirLeadRewardAndEnd() async throws {
        let (board, now) = try await board(.events)
        #expect(board.toClaim.map(\.name) == ["All-New Program", "Lost in a Theatrical Dream", "Enter the Knight",
                                              "Labyrinth: Auction Tycoon"])
        #expect(board.toClaim.map { let words = format.claimDetail($0); return words.lead + words.ends } == [
            "10 Master Tapes · ends Dec 9", "Pom-Pom · ends Jan 8", "Opening Act · ends Jan 8", "Polychromes · ends Jan 8",
        ])
        #expect(board.toClaim.map { EventsFormat.remaining($0.ends.timeIntervalSince(now)) }.map { $0.value + $0.unit }
            == ["4d", "34d", "34d", "34d"])
        let currency = EventReward("Polychromes", catalog: .bundled).art
        #expect(currency != .none)
        #expect(board.toClaim.map { EventsArt($0, catalog: PublicCatalog.bundled) } == [
            .cover(URL(string: "https://covers.stationpublic.invalid/all-new-program.png")!),
            .cover(URL(string: "https://covers.stationpublic.invalid/lost-in-a-theatrical-dream.png")!),
            currency, currency,
        ])
    }

    @Test func underADayTheEndIsATime() async throws {
        let (board, now) = try await board(.eventsUrgent)
        let first = try #require(board.toClaim.first)
        #expect(first.isUrgent)
        #expect(format.claimDetail(first).ends == "ends 2:59 AM")
        let left = EventsFormat.remaining(first.ends.timeIntervalSince(now))
        #expect(left.value + left.unit == "17h")
    }

    @Test func allClaimedNamesTheNextToOpen() async throws {
        let (board, _) = try await board(.eventsAllClaimed)
        #expect(board.allClaimed)
        #expect(board.claimed.count == 6)
        let next = try #require(board.nextOpening)
        #expect(format.nextOpens(next) == "Next opens Wed Dec 9 · Tea Party!")
        #expect(board.codes.waiting.isEmpty)
        #expect(board.codes.redeemed.count == 3 && board.codes.expired.count == 3)
    }

    @Test func codesReadTheirRewardsEndsAndHistory() async throws {
        let (board, now) = try await board(.events)
        let codes = board.codes
        #expect(codes.new.map { EventsCodeLine($0, now: now, format: format).detail } == [
            "200 Polychromes · ends Mon Dec 7", "100 Polychromes · ends Fri Dec 11",
        ])
        #expect(EventsFormat.polychromes(codes.newPolychromes) == "300 Polychromes")
        #expect(codes.redeemed.count == 1 && codes.expired.count == 3)
        #expect(EventsFormat.uidLine(codes.uid, region: codes.region) == "UID 1000····42 · America")
        let redeemed = try #require(codes.redeemed.first)
        #expect(EventsCodeLine(redeemed, now: now, format: format).detail == "60 Polychromes · 2 Bangboo modules")
        #expect(EventsCodeLine(redeemed, now: now, format: format).mark == .redeemed("Dec 2"))
        #expect(codes.expired.map { EventsCodeLine($0, now: now, format: format).mark } == [
            .ended("Ended Nov 30"), .ended("Ended Nov 28"), .ended("Ended Nov 24"),
        ])
    }

    @Test func doubleDropTitlesOmitTheBountyPrefixAndUseTheirMapIcons() throws {
        for event in PublicEventsFeedClient.bundled.events where event.isDoubleDrop {
            let start = event.window.interval(on: .america).start
            let card = try #require(EventsBoard.DoubleDrop(event, now: start, region: .america))
            #expect(!card.name.contains(":"))
            #expect(card.id == event.id)
            #expect(card.isActive)
        }
        let patrol = try #require(EventsArt.activityIcon(.areaPatrol))
        let combat = try #require(EventsArt.activityIcon(.combatSimulation))
        #expect(patrol == EventsArt.activityIcon(.routineCleanup))
        #expect(patrol != combat)
    }

    @Test func eventBarMeasuresElapsedTimeAndClampsOutsideTheWindow() {
        let start = Date(timeIntervalSince1970: 1000)
        let end = start.addingTimeInterval(100)
        #expect(EventsSpanBar(start: start, end: end, now: start - 10).share == 0)
        #expect(EventsSpanBar(start: start, end: end, now: start + 25).share == 0.25)
        #expect(EventsSpanBar(start: start, end: end, now: end + 10).share == 1)
        #expect(EventsSpanBar(start: start, end: start, now: start).share == 0)
    }

    @Test func doubleDropsReadActiveAndNext() async throws {
        let (board, now) = try await board(.events)
        #expect(board.doubleDrops.map(\.name) == ["Area Patrol", "Combat Simulation"])
        let (active, next) = (board.doubleDrops[0], board.doubleDrops[1])
        #expect(format.weekdayDay(active.window.end) == "Tue Dec 8")
        #expect(EventsFormat.remaining(active.window.end.timeIntervalSince(now)).value == "3")
        #expect("Starts \(format.weekdayDay(next.window.start)) · \(EventsFormat.length(next.window))"
            == "Starts Mon Dec 14 · one week")
        #expect(EventsFormat.remaining(next.window.start.timeIntervalSince(now)).value == "9")
    }

    @Test func comingReadsEachDay() async throws {
        let (board, _) = try await board(.events)
        let lines = board.coming.days.compactMap(EventsFormat.coming)
        #expect(board.coming.days.map { format.dayCaps($0.starts) } == ["DEC 9", "DEC 14", "DEC 16", "DEC 23", "JAN 1"])
        #expect(lines.map(\.title) == ["Speak Your Mind Tea Party!", "Combat Simulation", "Unbelievable Heart!",
                                       "Operation Maximum Decibels", "Surprises Are on the Way"])
        #expect(lines.map(\.detail) == ["Polychromes · namecard", "Double drops · one week", "Polychromes · Boopons",
                                        "+ Starbound Rendezvous", "Log in 7 days"])
        #expect(lines.map(\.trailing) == [.none, .doubleDrop, .none, .none, .polychromes(1_600)])
        let unannounced = try #require(board.coming.unannounced)
        #expect(unannounced.version == "3.5")
        #expect(format.dayCaps(unannounced.at) == "JAN 8")
        #expect(board.coming.banners.map(\.name) == ["Burning Night Into Day", "Radiant Timbre"])
    }

    @Test func timelineRefreshesPortraitsWhenTheCatalogTimestampIsReused() async throws {
        var inputs = try await openScene(.events).inputs
        let memo = EventsTimeline.Memo()
        func portraits(_ inputs: PublicInputs) throws -> [String] {
            let timeline = try #require(memo.value(for: EventsBoard(inputs), inputs: inputs, format: format))
            return timeline.lanes.flatMap(\.rows).joined().compactMap { item in
                guard case .banner(let name, .some, _, _) = item.kind else { return nil }
                return name
            }
        }
        #expect(try portraits(inputs).contains("Lighter"))
        let remaining = inputs.catalog.agents.filter { $0.name != "Lighter" }
        inputs.catalog = try PublicCatalog(generatedAt: inputs.catalog.generatedAt, agents: remaining, wEngines: [],
                                           bangboos: [], discSets: [], coming: [], codes: [])
        #expect(try !portraits(inputs).contains("Lighter"))
    }

    @Test func theTimelineSpansTheVersionsDays() async throws {
        let station = try await openScene(.events)
        let board = EventsBoard(station.inputs)
        let timeline = EventsTimeline(try #require(board.timeline), now: station.inputs.now, format: format) { _ in nil }

        #expect(timeline.domain == america(12, 2, 0, 0)...america(1, 8, 0, 0, year: 2027))
        #expect(timeline.ticks.map(\.label) == ["Dec 7", "14", "21", "28", "Jan 4"])
        #expect(timeline.ruler.map(\.label) == ["Dec 2", "7", "14", "21", "28", "Jan 4"])
        #expect(timeline.lanes.map(\.kicker) == ["Endgame", "Weekly", "2× drops", "Banners", "Events"])

        let endgame = timeline.lanes[0].rows.map { $0[0].caption }
        #expect(endgame == [PlayheadCaption("Deadly Assault", detail: "closes Sat 4:00 AM", urgent: true),
                            PlayheadCaption("Shiyu Defense", detail: "resets Fri Dec 11")])
        #expect(timeline.lanes[1].rows[0][0].caption == PlayheadCaption("Reset Mon 4:00 AM", detail: "in 2d 18h"))

        let banners = timeline.lanes[3].rows.map { $0.map(\.kind.label) }
        #expect(banners == [["Lighter", "Sunbringer"], ["Miyabi", "Robin"]])

        let events = timeline.lanes[4].rows.map { $0.map(\.kind.label) }
        #expect(events == [["Theatrical Dream · Enter the Knight · Auction Tycoon"], ["All-New Program", "Unbelievable Heart!"],
                           ["Tea Party!", "Maximum Decibels · Starbound Rendezvous"], ["Surprises"]])
    }

    @Test func rewardTilesNameWhatEachRewardIs() async throws {
        let (board, now) = try await board(.events)
        let event = try #require(EventDetailSheet.headline(board))
        #expect(event.name == "Lost in a Theatrical Dream")
        #expect(countdown(event.ends.timeIntervalSince(now)) == "34d 17h")
        #expect(format.weekdayDay(event.ends) == "Fri Jan 8")
        let tiles = event.rewards.map { EventReward($0, catalog: PublicCatalog.bundled) }
        #expect(tiles.map(\.name) == ["Pom-Pom", "Hamster Cage", "Polychromes", "The Hunt Begins"])
        #expect(tiles.map(\.kind) == ["Bangboo", "Pass", "Currency", "Event title"])
    }

    @Test func resolvesTheActualActivityFeedRewards() throws {
        let events = PublicEventsFeedClient.bundled.events
        for label in Set(events.flatMap(\.rewards)) {
            let reward = EventReward(label, catalog: .bundled)
            #expect(reward.art != .none, "Missing reward art for \(label)")
        }
        let dream = try #require(events.first { $0.name == "Lost in a Theatrical Dream" })
        let tiles = dream.rewards.map { EventReward($0, catalog: .bundled) }
        #expect(tiles.map(\.name) == ["Pom-Pom", "Hamster Cage", "The Hunt Begins", "Polychromes", "Upgrade materials"])
        #expect(Set(tiles.map(\.art)).count == tiles.count)
        let pass = try #require(CodexArtwork.materialIcon(named: "Hamster Cage Pass"))
        #expect(pass.host() == "act-webstatic.hoyoverse.com")
        #expect(tiles[1].art == .reward(pass))
    }

    @Test func distinguishesAgentAndBangbooWithTheSameName() throws {
        let robin = try #require(PublicCatalog.bundled.agent(named: "Robin"))
        let agent = EventReward("limited S-Rank Agent Robin", catalog: .bundled)
        let bangboo = EventReward("Bangboo Robin", catalog: .bundled)
        #expect(agent.art == .reward(robin.circleIcon))
        #expect(bangboo.kind == "Bangboo")
        #expect(bangboo.art != .none && bangboo.art != agent.art)
    }

    @Test func quantitiesAndPluralsDoNotChangeTheItemIcon() {
        for (name, counted) in [("Master Tape", "10 Master Tapes"), ("Polychrome", "Polychrome ×1,600"),
                                ("Hi-Fi Master Copy", "Hi-Fi Master Copies"), ("Denny", "Dennies"),
                                ("Senior Investigator Log", "Senior Investigator Logs")] {
            let icon = EventReward(name, catalog: .bundled).art
            #expect(icon != .none)
            #expect(EventReward(counted, catalog: .bundled).art == icon)
        }
        #expect(EventReward("10 Master Tapes", catalog: .bundled).kind == "Signal Search ×10")
        #expect(EventReward("two-piece set Drive Disc Yunkui Tales", catalog: .bundled).kind == "Drive Disc ×2")
        #expect(EventReward("Unknown item", catalog: .bundled).art == .none)
    }

    @Test func countdownsKeepTwoUnitsRoundedDown() {
        #expect(countdown(34 * 86_400 + 17 * 3600 + 59 * 60) == "34d 17h")
        #expect(countdown(18 * 3600 + 19 * 60 + 59) == "18h 19m")
        #expect(countdown(45 * 60 + 30) == "45m")
        #expect(countdown(-5) == "0m")
        #expect(EventsFormat.seconds(4.2) == "0:05")
        #expect(EventsFormat.seconds(65) == "1:05")
    }

    @Test func rewardsCountInTheirPlural() {
        #expect(EventsFormat.rewards([PublicReward("Polychrome ×30"), PublicReward("Denny ×5,000")])
            == "30 Polychromes · 5,000 Dennies")
        #expect(EventsFormat.reward(PublicReward("Bangboo Algorithm Module ×1")) == "1 Bangboo module")
        #expect(EventsFormat.shortName("Labyrinth: Auction Tycoon") == "Auction Tycoon")
        #expect(["Lost in a Theatrical Dream", "Surprises Are on the Way", "Enter the Knight", "Labyrinth: Auction Tycoon"]
            .map(EventsFormat.capsuleName) == ["Theatrical Dream", "Surprises", "Enter the Knight", "Auction Tycoon"])
        #expect(EventsFormat.loginDays("Log in for 7 days during the event to obtain 1,600 Polychromes.") == 7)
    }

    @Test func headStatusBuildsStructuredClaimTapeForEventsLCD() async throws {
        let (events, now) = try await board(.events)
        let status = try #require(format.headStatus(events, now: now))
        #expect(status.toClaim == 4)
        #expect(status.claimed == 2)
        #expect(status.versionTag == "v3.4 35D")

        let (allClaimed, claimedNow) = try await board(.eventsAllClaimed)
        let done = try #require(format.headStatus(allClaimed, now: claimedNow))
        #expect(done.toClaim == 0)
        #expect(done.claimed == 6)
        #expect(done.versionTag == "v3.4 34D")
    }
}
