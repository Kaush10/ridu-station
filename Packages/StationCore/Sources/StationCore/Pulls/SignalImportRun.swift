import Foundation

struct SignalLogPage: Hashable, Sendable {
    let uid: GameUID?
    let records: [PullRecord]
    let receivedAt: Date
}

struct SignalImportRun: Sendable {
    private static let pagesPerChannel = 500
    /// Pulls this close to the last sync may have reached HoYo's log after their channel was read.
    private static let syncMargin: TimeInterval = 3600

    enum Event: Sendable {
        case youPasteLink(SignalSearchLink)
        case youPasteBadLink
        case linkAccepted(GameUID?)
        case serverRefused(SignalSearchImporter.ImportError)
        case pageArrived(SignalLogPage)
        case youCancel
    }

    let archive: PullHistory
    private let archiveSyncedAt: Date?
    private(set) var state: SignalSearchImporter.State = .idle
    private(set) var link: SignalSearchLink?
    private(set) var cursor: PullID?
    private var seen: [PullID: PullRecord] = [:]
    private var requestedCursors: Set<PullID> = []
    private var added: [SignalChannel: Int] = [:]
    private var uid: GameUID?
    private var pityEvidence: [SignalChannel: SignalSearchImporter.PityEvidence] = [:]
    private var truncatedChannels: Set<SignalChannel> = []
    private var pullsSinceSRank: [PullID] = []
    private var canVerifyPity = true
    private(set) var progress = SignalSearchImporter.Progress()

    init(archive: PullHistory, archiveSyncedAt: Date? = nil) {
        self.archive = archive
        self.archiveSyncedAt = archiveSyncedAt
    }

    func applying(_ event: Event) -> SignalImportRun {
        var next = self
        switch (state, event) {
        case (.idle, .youPasteLink(let link)):
            next.link = link
            next.state = .validating
        case (.idle, .youPasteBadLink):
            next.state = .failed(.invalidURL)
        case (.validating, .linkAccepted(let uid)):
            next.uid = uid
            next.state = .fetching(channel: SignalChannel.importOrder[0], page: 1, importedCount: 0)
        case (.validating, .serverRefused(let error)), (.fetching, .serverRefused(let error)):
            next.state = .failed(error)
        case (.validating, .youCancel), (.fetching, .youCancel):
            next = SignalImportRun(archive: archive, archiveSyncedAt: archiveSyncedAt)
        case (.fetching(let channel, let page, let count), .pageArrived(let arrived)):
            next.receive(arrived, on: channel, page: page, importedCount: count)
        default:
            break
        }
        return next
    }

    private mutating func receive(_ arrived: SignalLogPage, on channel: SignalChannel, page: Int, importedCount: Int) {
        if let uid, let pageUID = arrived.uid, uid != pageUID {
            state = .failed(.unexpectedResponse(retcode: 0))
            return
        }
        progress.count(arrived.records)
        var hasUnseen = false
        var fresh = 0
        for record in arrived.records {
            if let previous = seen[record.id] {
                // A cursor can be repeated on another channel. It cannot establish that channel's pity.
                if previous.channel != channel {
                    canVerifyPity = false
                    pityEvidence[channel] = nil
                    continue
                }
                guard previous.isSamePull(as: record) else {
                    state = .failed(.unexpectedResponse(retcode: 0))
                    return
                }
                continue
            }
            seen[record.id] = record
            hasUnseen = true
            if !archive.contains(record.id) { fresh += 1 }
        }
        added[channel, default: 0] += fresh
        uid = uid ?? arrived.uid
        let count = importedCount + fresh
        let reachedSyncedPulls = arrived.records.contains(where: wasSynced)
        let needsEvidence = collectPityEvidence(from: arrived.records, on: channel)
        let hasFullPage = arrived.records.count >= SignalSearchImporter.pageSize
        let wantsMorePages = hasFullPage && (needsEvidence || (!reachedSyncedPulls && hasUnseen))
        if wantsMorePages {
            if page < Self.pagesPerChannel, let last = arrived.records.last, requestedCursors.insert(last.id).inserted {
                cursor = last.id
                state = .fetching(channel: channel, page: page + 1, importedCount: count)
                return
            }
            truncatedChannels.insert(channel)
        } else if hasFullPage, !reachedSyncedPulls, !hasUnseen {
            truncatedChannels.insert(channel)
        }
        cursor = nil
        requestedCursors.removeAll()
        pullsSinceSRank.removeAll(keepingCapacity: true)
        canVerifyPity = true
        let order = SignalChannel.importOrder
        if let index = order.firstIndex(of: channel), index + 1 < order.count {
            state = .fetching(channel: order[index + 1], page: 1, importedCount: count)
        } else if count == 0, archive.isEmpty {
            state = .failed(.emptyHistory)
        } else {
            let fetched = seen.values.filter { !archive.contains($0.id) }.sorted { $0.id < $1.id }
            state = .completed(SignalSearchImporter.Summary(uid: uid, importedAt: arrived.receivedAt,
                                                            history: archive.merging(fetched), added: added,
                                                            newRecords: fetched,
                                                            progress: progress, pityEvidence: pityEvidence,
                                                            truncatedChannels: truncatedChannels))
        }
    }

    /// A saved pull alone proves nothing about older ones: a file can hold it and miss the rest.
    private func wasSynced(_ record: PullRecord) -> Bool {
        guard let archiveSyncedAt, archive.contains(record.id) else { return false }
        return record.time <= archiveSyncedAt.addingTimeInterval(-Self.syncMargin)
    }

    /// The archive keeps its own row when HoYo sends the same pull with other details, so pity counted from HoYo's rows
    /// wouldn't describe the saved ones. A different time alone can't change pity or the guarantee.
    private func conflictsWithArchive(_ record: PullRecord) -> Bool {
        guard let saved = archive[record.id] else { return false }
        return saved.channel != record.channel || saved.itemID != record.itemID || saved.rarity != record.rarity
    }

    private mutating func collectPityEvidence(from records: [PullRecord], on channel: SignalChannel) -> Bool {
        guard canVerifyPity, pityEvidence[channel] == nil else { return false }
        let hardPity = GachaProbabilityEngine().model(for: channel).hardPity
        for record in records {
            guard pullsSinceSRank.last.map({ record.id < $0 }) != false, pullsSinceSRank.count < hardPity,
                  !conflictsWithArchive(record) else {
                canVerifyPity = false
                return false
            }
            if record.rarity == .s {
                pityEvidence[channel] = .init(newest: pullsSinceSRank.first ?? record.id, sRank: record.id,
                                              sRankItemID: record.itemID, pullsSinceS: pullsSinceSRank.count)
                return false
            }
            pullsSinceSRank.append(record.id)
        }
        return pullsSinceSRank.count < hardPity
    }
}
