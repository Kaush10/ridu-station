import Foundation
import StationCore

nonisolated struct PullsPityTransfer: Hashable, Sendable {
    struct Row: Hashable, Sendable, Identifiable {
        let channel: SignalChannel
        let current: PullPlanner.ChannelPity?
        let imported: GachaPity?
        let manualIsNewer: Bool

        var id: SignalChannel { channel }
        var planned: GachaPity { current?.pity ?? .fresh }

        var differsFromPlan: Bool {
            guard let imported else { return false }
            switch channel {
            case .exclusive, .wEngine: return imported != planned
            case .stable, .bangboo: return imported.pulls != planned.pulls
            }
        }
    }

    var offers: [Row] { rows.filter(\.differsFromPlan) }

    let uid: GameUID
    let checkedAt: Date?
    let rows: [Row]

    init(uid: GameUID, archive: PublicArchive, standardPool: StandardPool) {
        self.uid = uid
        let checkedAt = archive.pulls.lastSyncedAt(for: uid)
        self.checkedAt = checkedAt
        let planner = archive.plans.planner(of: uid)
        rows = SignalChannel.importOrder.map { channel in
            let current = planner.pity[channel]
            let imported = archive.pulls.verifiedPity(on: channel, for: uid, standardPool: standardPool)
            let manualIsNewer = current?.source == .manual && (current?.setAt ?? .distantPast) > (checkedAt ?? .distantPast)
            return Row(channel: channel, current: current, imported: imported, manualIsNewer: manualIsNewer)
        }
    }

    func apply(_ channels: Set<SignalChannel>, to archive: inout PublicArchive, standardPool: StandardPool,
               at now: Date) throws(PublicArchiveError) {
        guard archive.profiles.selectedUID == uid else { throw .pullAccountChanged }
        let latest = Self(uid: uid, archive: archive, standardPool: standardPool)
        let selection = offers.filter { channels.contains($0.channel) }
        guard !selection.isEmpty, selection.count == channels.count, latest.checkedAt == checkedAt,
              selection.allSatisfy({ latest.rows.contains($0) }) else { throw .pullPityReviewChanged }
        archive.plans.update(for: uid) { planner in
            for row in selection {
                if let pity = row.imported { planner.setImportedPity(pity, on: row.channel, at: now) }
            }
        }
    }
}

extension PublicStation {
    func transferPullPity(_ review: PullsPityTransfer, channels: Set<SignalChannel>) async -> Bool {
        guard review.uid == inputs.uid else { return false }
        let pool = inputs.catalog.standardPool
        let now = services.now()
        return await write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            try review.apply(channels, to: &archive, standardPool: pool, at: now)
        }
    }
}
