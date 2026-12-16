import Foundation
import StationCore
import Testing
@testable import StationPublicUI

@MainActor
struct PullsPitySheetTests {
    private let saved = GachaPity(pulls: 62, guaranteed: true)
    private let savedAt = america(12, 3, 12, 0)

    /// A station whose archive failed to open, and the folder swap that lets its next attempt succeed.
    private func stationBeforeArchive(_ services: PublicServices) async throws -> (PublicStation, () throws -> Void) {
        let folder = services.storeFolder
        let backup = folder.deletingLastPathComponent().appending(path: UUID().uuidString)
        try FileManager.default.moveItem(at: folder, to: backup)
        try Data().write(to: URL(filePath: folder.path, directoryHint: .notDirectory))
        let station = PublicStation(services: services)
        await station.openArchiveIfNeeded()
        #expect(station.store == nil && station.inputs.uid == nil)
        return (station, {
            try FileManager.default.removeItem(at: folder)
            try FileManager.default.moveItem(at: backup, to: folder)
        })
    }

    private func pity(of uid: GameUID?, in station: PublicStation) -> GachaPity {
        station.inputs.archive.plans.planner(of: uid).pity(on: .exclusive)
    }

    @Test func aLinkedEditSavesOnlyItsChannelAsManual() async throws {
        let station = try await openScene(.pulls)
        let before = station.inputs.archive.plans.planner(of: fixtureRole.uid)
        var draft = PullsPityDraft(station.inputs, channel: .exclusive)
        draft.count = "90"
        #expect(await draft.save(to: station) == false)
        draft.count = "45"
        draft.guaranteed = true
        #expect(await draft.save(to: station))
        let after = station.inputs.archive.plans.planner(of: fixtureRole.uid)
        #expect(after.pity(on: .exclusive) == GachaPity(pulls: 45, guaranteed: true))
        #expect(after.pity[.exclusive]?.source == .manual)
        #expect(after.pity[.wEngine] == before.pity[.wEngine])
        #expect(after.wallet == before.wallet)
        #expect(after.plans == before.plans)
    }

    @Test func aGuestEditPersists() async throws {
        let services = try PublicFixture.services(for: .todayColdStart)
        let station = PublicStation(services: services)
        await station.openArchiveIfNeeded()
        #expect(station.inputs.uid == nil)
        var draft = PullsPityDraft(station.inputs, channel: .wEngine)
        #expect(draft.count == "0")
        draft.count = "31"
        #expect(await draft.save(to: station))
        let persisted = try StationPublicStore(folder: services.storeFolder)
        let planner = await persisted.archive.plans.planner(of: nil)
        #expect(planner.pity(on: .wEngine) == GachaPity(pulls: 31, guaranteed: false))
    }

    @Test func aDraftOpenedBeforeTheArchiveCannotReplaceTheProxysPity() async throws {
        let services = try PublicFixture.services(for: .pulls)
        let uid = fixtureRole.uid
        try await StationPublicStore(folder: services.storeFolder).update { [saved, savedAt] archive in
            archive.plans.update(for: uid) { $0.setPity(saved, on: .exclusive, at: savedAt) }
        }
        let (station, restore) = try await stationBeforeArchive(services)
        var draft = PullsPityDraft(station.inputs, channel: .exclusive)
        draft.count = "5"
        try restore()

        #expect(await draft.save(to: station) == false)
        #expect(station.inputs.uid == uid)
        #expect(pity(of: uid, in: station) == saved)
        let persisted = try StationPublicStore(folder: services.storeFolder)
        #expect(await persisted.archive.plans.planner(of: uid).pity(on: .exclusive) == saved)
    }

    @Test func aDraftOpenedBeforeTheArchiveCannotReplaceTheGuestsPity() async throws {
        let services = try PublicFixture.services(for: .todayColdStart)
        try await StationPublicStore(folder: services.storeFolder).update { [saved, savedAt] archive in
            archive.plans.update(for: nil) { $0.setPity(saved, on: .exclusive, at: savedAt) }
        }
        let (station, restore) = try await stationBeforeArchive(services)
        var draft = PullsPityDraft(station.inputs, channel: .exclusive)
        draft.count = "5"
        try restore()

        #expect(await draft.save(to: station) == false)
        #expect(station.store != nil && station.inputs.uid == nil)
        #expect(pity(of: nil, in: station) == saved)
    }

    /// Both Proxies share a pity, so only the Proxy check can refuse this save.
    @Test func aDraftStaysWithItsProxyWhenTheNextOneHasTheSamePity() async throws {
        let services = try PublicFixture.services(for: .pulls)
        let first = fixtureRole.uid
        let uid = try #require(GameUID(rawValue: "1300002186"))
        let other = GameRole(uid: uid, region: .asia, nickname: "Alt", level: 1)
        try await StationPublicStore(folder: services.storeFolder).update { [saved, savedAt] archive in
            archive.profiles.upsert(other, linkedAccount: nil)
            for owner in [first, uid] {
                archive.plans.update(for: owner) { $0.setPity(saved, on: .exclusive, at: savedAt) }
            }
        }
        let station = PublicStation(services: services)
        await station.openArchiveIfNeeded()
        #expect(station.inputs.uid == first)
        var draft = PullsPityDraft(station.inputs, channel: .exclusive)
        draft.count = "5"

        await station.selectProfile(uid)
        #expect(station.inputs.uid == uid)
        #expect(await draft.save(to: station) == false)
        #expect(pity(of: uid, in: station) == saved)
        #expect(pity(of: first, in: station) == saved)
    }

    @Test func aDraftCannotUndoAGuaranteeSavedWhileItWasOpen() async throws {
        let station = try await openScene(.pulls)
        var draft = PullsPityDraft(station.inputs, channel: .exclusive)
        draft.count = "45"
        await station.toggleGuarantee(on: .exclusive)
        let toggled = pity(of: fixtureRole.uid, in: station)
        #expect(toggled.guaranteed != draft.guaranteed)
        #expect(await draft.save(to: station) == false)
        #expect(pity(of: fixtureRole.uid, in: station) == toggled)

        var reopened = PullsPityDraft(station.inputs, channel: .exclusive)
        reopened.count = "45"
        #expect(await reopened.save(to: station))
        #expect(pity(of: fixtureRole.uid, in: station) == GachaPity(pulls: 45, guaranteed: toggled.guaranteed))
    }
}
