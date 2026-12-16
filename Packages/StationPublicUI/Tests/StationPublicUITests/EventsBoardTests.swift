import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct EventsBoardTests {
    @Test func eventClaimLandingAfterAProfileSwitchKeepsItsOwner() async throws {
        let station = try await openScene(.account)
        let owner = try #require(station.inputs.uid)
        let alt = GameRole(uid: try #require(GameUID(rawValue: "1300002186")), region: .asia, nickname: "Alt", level: 1)
        await station.write { $0.profiles.upsert(alt, linkedAccount: nil) }
        let eventID = "fixture-event"
        let land = { await station.setClaimed(true, eventID: eventID, for: owner) }
        await station.selectProfile(alt.uid)
        await land()
        #expect(station.inputs.archive.claims.claimedEventIDs(of: owner).contains(eventID))
        #expect(!station.inputs.archive.claims.claimedEventIDs(of: alt.uid).contains(eventID))
    }

    @Test func rootMatchesPaper() async throws {
        let station = try await openScene(.events)
        let board = EventsBoard(station.inputs)

        #expect(board.version?.number == "3.4")
        #expect(board.version?.name == "The Finality of the Day")
        #expect(board.version?.daysLeft == 35)
        #expect(board.lip == .amber)
        #expect(board.toClaim.map(\.name) == [
            "All-New Program", "Lost in a Theatrical Dream", "Enter the Knight", "Labyrinth: Auction Tycoon",
        ])
        #expect(board.toClaim.map(\.leadReward) == ["10 Master Tapes", "Pom-Pom", "Opening Act", "Polychromes"])
        #expect(board.toClaim.map(\.ends) == [
            america(12, 9, 2, 59, 59), america(1, 8, 2, 59, 59, year: 2027), america(1, 8, 2, 59, 59, year: 2027),
            america(1, 8, 2, 59, 59, year: 2027),
        ])
        #expect(board.toClaim.map { $0.cover != nil } == [true, true, false, false])
        #expect(board.claimed.map(\.name) == ["Special Visitor", "Potential Hypothesis"])
        #expect(board.endingSoon.isEmpty)
        #expect(board.doubleDrops.map(\.name) == ["Area Patrol", "Combat Simulation"])
        #expect(board.doubleDrops.map(\.isActive) == [true, false])
        #expect(board.doubleDrops.map(\.window.start) == [america(12, 1, 4, 0), america(12, 14, 4, 0)])

        let lost = try #require(EventsBoard.event("Lost in a Theatrical Dream", in: station.inputs))
        #expect(lost.starts == america(12, 2, 2, 0))
        #expect(lost.rewards == ["Pom-Pom", "Hamster Cage Pass", "Polychromes", "event title The Hunt Begins"])
        #expect(lost.isClaimed == false)
    }

    @Test func deadlinesLeadWithTheEndgameClose() async throws {
        let board = EventsBoard(try await openScene(.events).inputs)

        #expect(board.deadlines.prefix(4).map(\.at) == [
            america(12, 5, 4, 0), america(12, 7, 4, 0), america(12, 8, 3, 59, 59), america(12, 9, 2, 59, 59),
        ])
        #expect(board.deadlines.first?.kind == .endgame(assaultDeadline))
        #expect(board.deadlines.first?.isUrgent == true)
        #expect(board.deadlines.dropFirst().allSatisfy { !$0.isUrgent })
        let timeline = try #require(board.timeline)
        #expect(timeline.weeklyResets.prefix(2) == [america(12, 7, 4, 0), america(12, 14, 4, 0)])
        #expect(timeline.banners.map(\.featured) == [["Lighter"], ["Miyabi"], ["Blazing Laurel"], ["Hailstorm Shrine"],
                                                      ["Sunbringer"], ["Robin"]])
        #expect(timeline.endgame.map(\.closes) == [america(12, 5, 4, 0), america(12, 11, 3, 59, 59)])
    }

    @Test func codesSplitIntoNewRedeemedAndExpired() async throws {
        let codes = EventsBoard(try await openScene(.events).inputs).codes

        #expect(codes.new.map(\.code) == ["FINALITY34", "NEWERIDU34"])
        #expect(codes.new.map(\.rewards) == [[PublicReward("Polychrome ×200")], [PublicReward("Polychrome ×100")]])
        #expect(codes.new.first?.rewards.first == PublicReward("Polychrome ×200"))
        #expect(codes.new.first?.rewards.first?.count == 200)
        #expect(codes.new.map(\.expires) == [america(12, 7, 23, 59, 59), america(12, 11, 23, 59, 59)])
        #expect(codes.newPolychromes == 300)
        #expect(codes.redeemed.map(\.code) == ["STATION2DEC"])
        #expect(codes.redeemed.first?.status == .redeemed(at: america(12, 2, 20, 12)))
        #expect(codes.expired.map(\.code) == ["NOVEMBER23ZZ", "HOLLOWDAY", "LIVE34FINALE"])
        #expect(codes.uid?.rawValue == "1000000042")
        #expect(codes.canRedeem)
        #expect(codes.new.map(\.status) == [.new(CodeRedemption(accountLinked: true)), .new(CodeRedemption(accountLinked: true))])
    }

    @Test func comingGroupsUpcomingEventsByDayAndNamesTheUnannouncedVersion() async throws {
        let coming = EventsBoard(try await openScene(.events).inputs).coming

        #expect(coming.banners.map(\.name) == ["Burning Night Into Day", "Radiant Timbre"])
        #expect(coming.banners.map(\.featured) == [["Sunbringer"], ["Robin"]])
        #expect(coming.banners.first?.window.start == america(12, 12, 0, 0))
        #expect(coming.days.map(\.starts) == [
            america(12, 9, 0, 0), america(12, 14, 0, 0), america(12, 16, 0, 0), america(12, 23, 0, 0),
            america(1, 1, 0, 0, year: 2027),
        ])
        #expect(coming.days.map { $0.events.map(\.name) } == [
            ["Speak Your Mind Tea Party!"], ["Combat Simulation"], ["Unbelievable Heart!"],
            ["Operation Maximum Decibels", "Starbound Rendezvous"], ["Surprises Are on the Way"],
        ])
        #expect(coming.days[0].events[0].leadReward == "Polychromes")
        #expect(coming.unannounced == .init(version: "3.5", at: america(1, 8, 17, 0, year: 2027)))
    }

    @Test func allClaimedPointsAtTheNextOpening() async throws {
        let board = EventsBoard(try await openScene(.eventsAllClaimed).inputs)

        #expect(board.version?.daysLeft == 34)
        #expect(board.lip == .green)
        #expect(board.toClaim.isEmpty)
        #expect(board.claimed.count == 6)
        #expect(board.allClaimed)
        #expect(board.nextOpening?.name == "Speak Your Mind Tea Party!")
        #expect(board.nextOpening?.starts == america(12, 9, 4, 0))
        #expect(board.doubleDrops.map(\.isActive) == [true, false])
        #expect(board.codes.new.isEmpty)
        #expect(board.codes.redeemed.map(\.code) == ["FINALITY34", "NEWERIDU34", "STATION2DEC"])
        #expect(board.codes.expired.count == 3)
    }

    @Test func anEventEndingWithinADayTurnsTheLipAmber() async throws {
        let board = EventsBoard(try await openScene(.eventsUrgent).inputs)

        #expect(board.version?.daysLeft == 31)
        #expect(board.lip == .amber)
        #expect(board.toClaim.count == 4)
        #expect(board.endingSoon.map(\.name) == ["All-New Program"])
        #expect(board.endingSoon.first?.ends == america(12, 9, 2, 59, 59))
    }

    @Test func offWeekHasNoLiveDoubleDropsAndNoAnnouncedBanners() async throws {
        let board = EventsBoard(try await openScene(.eventsOffWeek).inputs)

        #expect(board.version?.daysLeft == 27)
        #expect(board.lip == .unlit)
        #expect(board.toClaim.map(\.name) == [
            "Speak Your Mind Tea Party!", "Lost in a Theatrical Dream", "Enter the Knight", "Labyrinth: Auction Tycoon",
        ])
        #expect(board.doubleDrops.map(\.name) == ["Combat Simulation"])
        #expect(board.doubleDrops.contains(where: \.isActive) == false)
        #expect(board.coming.banners.isEmpty)
        #expect(board.coming.unannounced?.version == "3.5")
    }

    @Test func redeemingDrivesEachCodeThroughItsLifecycle() async throws {
        let station = try await openScene(.eventsCodes)
        let finality = CodeRedemption.Code(rawValue: "FINALITY34")!
        let neweridu = CodeRedemption.Code(rawValue: "NEWERIDU34")!

        await station.redeem(finality)
        await station.redeem(neweridu)
        let codes = EventsBoard(station.inputs).codes

        #expect(codes.new.map(\.code) == ["FINALITY34", "NEWERIDU34"])
        #expect(station.inputs.redemption(of: finality).phase == .redeemed)
        #expect(station.inputs.redemption(of: neweridu).phase == .alreadyRedeemed)
        #expect(station.inputs.archive.claims.settledCodes(of: fixtureRole.uid) == [
            finality, neweridu, CodeRedemption.Code(rawValue: "STATION2DEC")!,
        ])
    }

    @Test func withoutHoYoLABCodesAreCopyOnly() async throws {
        let station = try await openScene(.todayColdStart)
        let codes = EventsBoard(station.inputs).codes

        #expect(codes.canRedeem == false)
        #expect(codes.uid == nil)
        #expect(codes.new.map(\.status) == [.new(CodeRedemption(accountLinked: false)),
                                            .new(CodeRedemption(accountLinked: false))])
        await station.redeem(CodeRedemption.Code(rawValue: "FINALITY34")!)
        #expect(station.inputs.redemptions.isEmpty)
    }

    @Test func markingAnEventClaimedMovesIt() async throws {
        let station = try await openScene(.events)
        await station.setClaimed(true, eventID: "All-New Program@2026-12-02 15:00:00")

        let board = EventsBoard(station.inputs)
        #expect(board.toClaim.map(\.name) == ["Lost in a Theatrical Dream", "Enter the Knight", "Labyrinth: Auction Tycoon"])
        #expect(board.claimed.map(\.name) == ["All-New Program", "Special Visitor", "Potential Hypothesis"])

        await station.setClaimed(false, eventID: "All-New Program@2026-12-02 15:00:00")
        #expect(EventsBoard(station.inputs).toClaim.count == 4)
    }

    @Test func onlyTheLastClaimCatchesUp() async throws {
        let station = try await openScene(.events)
        var left: [Int] = []
        var caughtUp: [Bool] = []
        for row in EventsBoard(station.inputs).toClaim {
            await station.setClaimed(true, eventID: row.id)
            let board = station.eventsBoard
            left.append(board.toClaim.count)
            caughtUp.append(board.allClaimed)
        }

        #expect(left == [3, 2, 1, 0])
        #expect(caughtUp == [false, false, false, true])
        #expect(station.eventsBoard.claimed.count == 6)
    }
}
