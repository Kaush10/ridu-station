import Foundation
import StationCore

nonisolated public struct PublicInputs: Equatable, Sendable {
    public var now: Date
    public var account: PublicAccount
    public var archive: PublicArchive
    public var gate: HoYoLABReadGate
    public var isReading: Bool
    public var checkIn: CheckIn?
    public var events: CatalogFeed<PublicEventsFeedClient.Snapshot>?
    public var banners: CatalogFeed<[SignalBanner]>?
    public var catalog: PublicCatalog
    public var catalogCheckedAt: Date?
    public var redemptions: [CodeRedemption.Code: CodeRedemption]
    public var fallbackRegion: ServerRegion
    public var agentReads = AgentReads()
    public var companion = PublicCompanionState()
    public var remoteArt = true
    public var notify = PublicNotifySettings()
    public var notifyPermission = PublicNotifyPermission.unknown
    public var backup = PublicBackupFacts()
    public var quarantinedArchive: URL?

    public init(now: Date, account: PublicAccount = .none, archive: PublicArchive = PublicArchive(),
                gate: HoYoLABReadGate = .open, isReading: Bool = false, checkIn: CheckIn? = nil,
                events: CatalogFeed<PublicEventsFeedClient.Snapshot>? = nil,
                banners: CatalogFeed<[SignalBanner]>? = nil, catalog: PublicCatalog = .bundled,
                catalogCheckedAt: Date? = nil, redemptions: [CodeRedemption.Code: CodeRedemption] = [:],
                fallbackRegion: ServerRegion = .america) {
        self.now = now
        self.account = account
        self.archive = archive
        self.gate = gate
        self.isReading = isReading
        self.checkIn = checkIn
        self.events = events
        self.banners = banners
        self.catalog = catalog
        self.catalogCheckedAt = catalogCheckedAt
        self.redemptions = redemptions
        self.fallbackRegion = fallbackRegion
    }

    public var region: ServerRegion { account.role?.region ?? fallbackRegion }

    public var clock: GameClock { region.clock }

    public var uid: GameUID? { account.role?.uid }

    public var today: TodaySnapshot? { uid.flatMap { archive.today[$0] } }

    /// The account's last HoYoLAB index read, kept in the archive so it survives an expired session.
    public var stats: HoYoLABAccountStats? { uid.flatMap { archive.roster[$0].stats?.value } }

    public func redemption(of code: CodeRedemption.Code) -> CodeRedemption {
        redemptions[code] ?? CodeRedemption(accountLinked: account.isLinked)
    }
}
