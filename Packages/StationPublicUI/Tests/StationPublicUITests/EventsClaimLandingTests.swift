import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct EventsClaimLandingTests {
    /// The events scene with every claim but one made.
    private func oneLeft() async throws -> (station: PublicStation, last: String) {
        let station = try await openScene(.events)
        let ids = station.eventsBoard.toClaim.map(\.id)
        for id in ids.dropLast() { await station.setClaimed(true, eventID: id) }
        return (station, try #require(ids.last))
    }

    @Test func onlyTheTickOnTheLastRowFinishes() async throws {
        let station = try await openScene(.events)
        let landing = EventsClaimLanding()
        var finished: [Bool] = []
        for row in station.eventsBoard.toClaim {
            landing.tick(row.id, on: station, after: .zero)
            await landing.rows[row.id]?.value
            finished.append(landing.hasFinished)
        }
        #expect(finished == [false, false, false, true])
        #expect(station.eventsBoard.allClaimed)
    }

    @Test func aCompletedEventCanBeUndoneAndClaimedAgain() async throws {
        let station = try await openScene(.eventsAllClaimed)
        let completed = station.eventsBoard.claimed.map(\.id)
        let id = try #require(completed.last)
        await station.setClaimed(false, eventID: id)
        #expect(station.eventsBoard.toClaim.map(\.id) == [id])
        #expect(station.eventsBoard.claimed.map(\.id) == Array(completed.dropLast()))

        let landing = EventsClaimLanding()
        landing.tick(id, on: station, after: .zero)
        await landing.rows[id]?.value
        #expect(landing.hasFinished)
        #expect(station.eventsBoard.allClaimed)
        #expect(station.eventsBoard.claimed.map(\.id) == completed)
    }

    @Test func rapidTicksDownTheListFinish() async throws {
        let station = try await openScene(.events)
        let landing = EventsClaimLanding()
        for row in station.eventsBoard.toClaim { landing.tick(row.id, on: station, after: .zero) }
        let ticks = Array(landing.rows.values)
        #expect(ticks.count == 4)
        for tick in ticks { await tick.value }
        #expect(station.eventsBoard.allClaimed)
        #expect(landing.hasFinished)
    }

    @Test func untickingBeforeTheClaimLandsLeavesItUnclaimed() async throws {
        let (station, last) = try await oneLeft()
        let landing = EventsClaimLanding()
        landing.tick(last, on: station, after: .seconds(60))
        let tick = try #require(landing.rows[last])
        landing.tick(last, on: station)
        await tick.value
        #expect(station.eventsBoard.toClaim.map(\.id) == [last])
        #expect(landing.rows.isEmpty)
        #expect(!landing.hasFinished)
    }

    @Test func untickingWhileTheClaimSavesTakesItBack() async throws {
        let (station, last) = try await oneLeft()
        let landing = EventsClaimLanding()
        landing.tick(last, on: station, after: .zero)
        let tick = try #require(landing.rows[last])
        while !landing.isFinishing { await Task.yield() }
        landing.tick(last, on: station)
        await tick.value
        #expect(station.eventsBoard.toClaim.map(\.id) == [last])
        #expect(!landing.isFinishing)
        #expect(!landing.hasFinished)
    }

    @Test func aClaimMadeElsewhereFirstDoesNotFinish() async throws {
        let (station, last) = try await oneLeft()
        let landing = EventsClaimLanding()
        landing.tick(last, on: station, after: .milliseconds(500))
        await station.setClaimed(true, eventID: last)
        #expect(station.eventsBoard.allClaimed)
        await landing.rows[last]?.value
        #expect(!landing.isFinishing)
        #expect(!landing.hasFinished)
    }

    @Test func aProfileSwitchBeforeTheClaimLandsDoesNotFinish() async throws {
        let (station, last) = try await oneLeft()
        let owner = try #require(station.inputs.uid)
        let alt = GameRole(uid: try #require(GameUID(rawValue: "1300002186")), region: .asia, nickname: "Alt", level: 1)
        await station.write { $0.profiles.upsert(alt, linkedAccount: nil) }
        let landing = EventsClaimLanding()
        landing.tick(last, on: station, after: .milliseconds(500))
        await station.selectProfile(alt.uid)
        await landing.rows[last]?.value
        #expect(station.inputs.uid == alt.uid)
        #expect(station.inputs.archive.claims.claimedEventIDs(of: owner).contains(last))
        #expect(!landing.isFinishing)
        #expect(!landing.hasFinished)
    }

    @Test func aFailedSaveGivesTheRowBackAndDoesNotFinish() async throws {
        let (station, last) = try await oneLeft()
        let file = station.services.storeFolder.appending(path: StationPublicStore.archiveFileName)
        let backup = file.appendingPathExtension("bak")
        try FileManager.default.moveItem(at: file, to: backup)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        let landing = EventsClaimLanding()
        landing.tick(last, on: station, after: .zero)
        await landing.rows[last]?.value
        #expect(station.writeError != nil)
        #expect(landing.rows.isEmpty)
        #expect(!landing.isFinishing)
        #expect(!landing.hasFinished)

        try FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: backup, to: file)
        landing.tick(last, on: station, after: .zero)
        await landing.rows[last]?.value
        #expect(station.eventsBoard.allClaimed)
        #expect(landing.hasFinished)
    }
}
