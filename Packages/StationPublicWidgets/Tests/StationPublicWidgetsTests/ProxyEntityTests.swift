import StationPublicUI
import Foundation
import StationCore
import Testing
@testable import StationPublicWidgets

struct ProxyEntityTests {
    @Test func everyProxyOnThePhoneIsOfferedAndTheSelectedOneIsTheDefault() throws {
        var archive = PublicArchive()
        archive.profiles.upsert(GameRole(uid: GameUID(rawValue: "1500000077")!, region: .europe, nickname: "Proxy EU", level: 41),
                                linkedAccount: nil)
        archive.profiles.upsert(GameRole(uid: GameUID(rawValue: "1000000042")!, region: .america, nickname: "Proxy", level: 60),
                                linkedAccount: nil)
        let snapshot = PublicWidgetSnapshot(archive: archive, facts: PublicWidgetFacts(feed: nil, checkIn: nil, gate: .open))

        let entities = PublicProxyQuery.entities(in: snapshot)
        #expect(entities.map(\.id) == ["1000000042", "1500000077"])
        #expect(entities.map(\.nickname) == ["Proxy", "Proxy EU"])
        #expect(PublicWidgetFormat.maskedUID(GameUID(rawValue: "1000000042")!) == "1000····42")
        #expect(PublicProxyQuery.defaultEntity(in: snapshot)?.id == "1500000077")
        #expect(PublicProxyQuery.entities(in: nil).isEmpty)
        #expect(PublicProxyQuery.defaultEntity(in: nil) == nil)
    }

    @Test func aWidgetPinnedToAProxyShowsItAndFallsBackWhenItIsGone() throws {
        var archive = PublicArchive()
        archive.profiles.upsert(GameRole(uid: GameUID(rawValue: "1000000042")!, region: .america, nickname: "Proxy", level: 60),
                                linkedAccount: nil)
        archive.profiles.upsert(GameRole(uid: GameUID(rawValue: "1500000077")!, region: .europe, nickname: "Proxy EU", level: 41),
                                linkedAccount: nil)
        let snapshot = PublicWidgetSnapshot(archive: archive, facts: PublicWidgetFacts(feed: nil, checkIn: nil, gate: .open))
        let source = PublicWidgetSource(snapshot: snapshot, fallbackRegion: .america)
        let now = Date(timeIntervalSince1970: 1_796_395_260)

        #expect(PublicWidgetBoard.face(source, uid: GameUID(rawValue: "1500000077"), at: now).proxy?.region == .europe)
        #expect(PublicWidgetBoard.face(source, uid: nil, at: now).proxy?.nickname == "Proxy")
        #expect(PublicWidgetBoard.face(source, uid: GameUID(rawValue: "1999999999"), at: now).proxy?.nickname == "Proxy")
    }
}
