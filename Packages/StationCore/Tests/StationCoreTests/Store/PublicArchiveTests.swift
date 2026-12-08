import Foundation
import Testing
@testable import StationCore

struct PublicArchiveTests {
    let uid = StoreFixtures.uid

    @Test func profilesAreKeyedByUIDAndTheFirstOneIsSelected() throws {
        var profiles = PublicProfiles()
        profiles.upsert(StoreFixtures.role, linkedAccount: StoreFixtures.account)
        profiles.upsert(StoreFixtures.otherRole, linkedAccount: nil)
        profiles.upsert(GameRole(uid: uid, region: .america, nickname: "Proxy", level: 61), linkedAccount: StoreFixtures.account)

        #expect(profiles.all.map(\.uid.rawValue) == ["1000000042", "1500000077"])
        #expect(profiles.selected?.role.level == 61)
        #expect(profiles.selected?.linkedAccount?.rawValue == "200000042")
        try profiles.select(StoreFixtures.otherUID)
        #expect(profiles.selected?.role.nickname == "Proxy EU")
        #expect(throws: PublicArchiveError.unknownProfile(GameUID(rawValue: "1300000001")!)) {
            try profiles.select(GameUID(rawValue: "1300000001")!)
        }
    }

    @Test func decodingRejectsASelectionWithoutAProfile() throws {
        let json = #"{"byUID":{"1000000042":{"role":{"uid":"1000000042","region":"prod_gf_us","nickname":"Proxy","level":60}}},"selectedUID":"1500000077"}"#
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(PublicProfiles.self, from: Data(json.utf8)) }
        let selected = json.replacingOccurrences(of: "1500000077", with: "1000000042")
        #expect(try JSONDecoder().decode(PublicProfiles.self, from: Data(selected.utf8)).selected?.role.nickname == "Proxy")
    }

    @Test func missingSelectionRecoversTheFirstSavedProfile() throws {
        var profiles = PublicProfiles()
        profiles.upsert(StoreFixtures.otherRole, linkedAccount: nil)
        profiles.upsert(StoreFixtures.role, linkedAccount: StoreFixtures.account)
        let data = try JSONEncoder().encode(profiles)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "selectedUID")
        let restored = try JSONDecoder().decode(PublicProfiles.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(restored.selected?.role == StoreFixtures.role)
        #expect(restored.all == profiles.all)
    }

    @Test func todayNeedsAKnownProfileAndFeedsTheCacheAndTheMatrix() throws {
        var archive = PublicArchive()
        #expect(throws: PublicArchiveError.unknownProfile(uid)) { try archive.recordToday(StoreFixtures.today(engagement: 400)) }
        #expect(archive == PublicArchive())

        archive.profiles.upsert(StoreFixtures.role, linkedAccount: nil)
        try archive.recordToday(StoreFixtures.today(engagement: 400))
        try archive.recordToday(StoreFixtures.today(engagement: 90, at: StoreFixtures.time("2026-12-04T08:00:00-05:00"),
                                                    battery: 150))
        #expect(archive.today[uid]?.battery.current == 182)
        #expect(archive.activity.state(of: uid, on: StoreFixtures.day("2026-12-04")) == .dailiesComplete)
    }

    @Test func theNotoriousHuntUsesTheProfilesServerWeek() throws {
        var archive = StoreFixtures.archiveWithProfile()
        try archive.setNotoriousHuntClears(2, for: uid, at: StoreFixtures.now)
        #expect(try archive.notoriousHunt(of: uid, at: StoreFixtures.now).clears == 2)
        #expect(try archive.notoriousHunt(of: uid, at: StoreFixtures.time("2026-12-07T08:59:00Z")).clears == 2)
        #expect(try archive.notoriousHunt(of: uid, at: StoreFixtures.time("2026-12-07T09:00:00Z")).clears == 0)
        #expect(throws: PublicArchiveError.unknownProfile(StoreFixtures.otherUID)) {
            try archive.setNotoriousHuntClears(1, for: StoreFixtures.otherUID, at: StoreFixtures.now)
        }
    }

    @Test func aFullArchiveRoundTripsThroughJSON() throws {
        let archive = try StoreFixtures.fullArchive()
        let data = try StoreFiles.encoder().encode(archive)
        #expect(try StoreFiles.decoder().decode(PublicArchive.self, from: data) == archive)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""schemaVersion" : 1"#))
        #expect(text.contains(#""2026-12-04" : {"#))
        #expect(text.contains(#""1000000042" : {"#))
    }

    @Test func schemaOneCanOmitActivityButRejectsAnInvalidActivityPayload() throws {
        let current = try StoreFiles.encoder().encode(StoreFixtures.archiveWithProfile())
        var archive = try #require(JSONSerialization.jsonObject(with: current) as? [String: Any])
        archive.removeValue(forKey: "activity")
        let data = try JSONSerialization.data(withJSONObject: archive)
        let restored = try StoreFiles.decoder().decode(PublicArchive.self, from: data)
        #expect(restored.profiles.selectedUID == uid)
        #expect(restored.activity == PlayActivityMatrix())

        archive["activity"] = "broken"
        let damaged = try JSONSerialization.data(withJSONObject: archive)
        #expect(throws: DecodingError.self) { try StoreFiles.decoder().decode(PublicArchive.self, from: damaged) }
    }

    @Test func mergingIsIdempotentAndKeepsTheNewerToday() throws {
        let phone = try StoreFixtures.fullArchive()
        var backup = PublicArchive()
        backup.profiles.upsert(GameRole(uid: uid, region: .america, nickname: "Old name", level: 55), linkedAccount: nil)
        backup.profiles.upsert(GameRole(uid: GameUID(rawValue: "1700000003")!, region: .twHKMO, nickname: "TW", level: 30),
                               linkedAccount: nil)
        try backup.recordToday(StoreFixtures.today(engagement: 400, at: StoreFixtures.time("2026-12-04T11:00:00-05:00"),
                                                   battery: 196))
        backup.pulls.merge([StoreFixtures.pull(1_700_000_002, 1091, .s), StoreFixtures.pull(1_700_000_009)], for: uid)

        let merged = phone.merging(backup)
        #expect(merged.profiles[uid]?.role.nickname == "Proxy")
        #expect(merged.profiles.all.count == 3)
        #expect(merged.profiles.selectedUID == uid)
        #expect(merged.today[uid]?.battery.current == 196)
        #expect(merged.pulls.history(of: uid).records.map(\.id.rawValue) == [1_700_000_001, 1_700_000_002, 1_700_000_009])
        #expect(merged.plans.planner(of: uid) == phone.plans.planner(of: uid))
        #expect(merged.merging(backup) == merged)
        #expect(merged.merging(phone) == merged)
        #expect(phone.merging(phone) == phone)
    }
}
