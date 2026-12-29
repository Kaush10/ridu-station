import Foundation
import Observation
import StationCore
#if os(iOS)
import WatchConnectivity
#endif

/// Apple Watch pairing and sync status, for Settings to read.
@Observable
public final class WatchPairingState {
    /// False on a device that can't pair a watch.
    public fileprivate(set) var isSupported = false
    fileprivate var session = WatchSessionStatus()
    public fileprivate(set) var lastSyncedAt: Date?
    public fileprivate(set) var lastError: String?

    public var activationState: WatchActivationState { session.activationState }
    public var isPaired: Bool { session.isPaired }
    public var isWatchAppInstalled: Bool { session.isWatchAppInstalled }
    public var isReachable: Bool { session.isReachable }
}

/// Keeps the Watch's copy of the station current and runs the commands it sends.
public final class WatchCompanionBridge: WatchSessionHandler {
    /// Hard serialized binary-plist ceiling safely below WatchConnectivity's 65 KB `updateApplicationContext` limit.
    nonisolated public static let maxApplicationContextBytes = 56 * 1024

    public let pairing = WatchPairingState()

    private let transport: (any WatchSessionTransport)?
    private let maxContextBytes: Int
    private weak var station: PublicStation?
    private var snapshotStore: WatchSnapshotStore?
    private var published: WatchStationSnapshot?
    private var sentRevision: UInt64?
    private var lastSentSnapshot: WatchStationSnapshot?
    private var lastEvaluatedSnapshot: WatchStationSnapshot?
    /// Reading this decodes and re-encodes a JPEG, so it's kept until a preset or the account changes.
    private var checkedInArt: (uid: GameUID, data: Data?)?

    public init(transport: (any WatchSessionTransport)?,
                maxContextBytes: Int = WatchCompanionBridge.maxApplicationContextBytes) {
        self.transport = transport
        self.maxContextBytes = min(max(maxContextBytes, 1), Self.maxApplicationContextBytes)
    }

    /// Activates at launch, not at first appearance: a message from the Watch can launch the app in the background.
    func start(_ station: PublicStation) {
        guard let transport else { return }
        self.station = station
        let folder = station.services.storeFolder.appending(path: WatchSnapshotStore.folderName, directoryHint: .isDirectory)
        let store = WatchSnapshotStore(folder: folder)
        snapshotStore = store
        published = store.load()
        pairing.isSupported = true
        transport.activate(handler: self)
        let changes = Observations<Void, Never>.untilFinished { [weak station] in
            guard let station else { return .finish }
            _ = station.inputs
            #if RIDU_PAID_PASS && os(iOS)
            _ = StationIconStore.shared.craft
            #endif
            return .next(())
        }
        Task { [weak self] in
            for await _ in changes {
                guard let self, self.pairing.session.canReceive else { continue }
                if let offer = self.station?.watchOffer { self.send(offer) }
            }
        }
    }

    /// Rebuilds the snapshot and sends it even when the Watch already has the same content.
    public func syncNow() {
        sentRevision = nil
        lastSentSnapshot = nil
        lastEvaluatedSnapshot = nil
        checkedInArt = nil
        sendCurrent(force: true)
    }

    public func watchSessionChanged(_ status: WatchSessionStatus, error: String?) {
        pairing.session = status
        guard status.canReceive else {
            if !status.isPaired || !status.isWatchAppInstalled {
                sentRevision = nil
                lastSentSnapshot = nil
                lastEvaluatedSnapshot = nil
            }
            // Unpaired, not-installed, and inactive sessions are normal lifecycle states, not sync errors.
            if !status.isPaired || !status.isWatchAppInstalled || status.activationState == .inactive {
                pairing.lastError = nil
            } else {
                pairing.lastError = error
            }
            return
        }
        pairing.lastError = error
        sendCurrent(force: false)
    }

    func syncSelection() {
        checkedInArt = nil
        if let offer = station?.currentWatchOffer { send(offer) }
    }

    /// Encodes and pushes a snapshot through the bounded-payload and deduplication guards.
    /// Returns `true` when a new payload was delivered to `updateApplicationContext`.
    @discardableResult
    public func push(_ snapshot: WatchStationSnapshot, force: Bool = false) -> Bool {
        lastEvaluatedSnapshot = nil
        return sendContext(snapshot, force: force)
    }

    /// Deterministically trims optional and secondary details until the WatchConnectivity application context
    /// fits within `maxBytes` (clamped at `maxApplicationContextBytes`, well below the 65 KB WatchConnectivity limit).
    nonisolated public static func preparedApplicationContext(
        for snapshot: WatchStationSnapshot,
        maxBytes: Int = maxApplicationContextBytes
    ) -> (snapshot: WatchStationSnapshot, context: [String: Any], serializedBytes: Int)? {
        let budget = min(max(maxBytes, 0), maxApplicationContextBytes)

        func fit(_ candidate: WatchStationSnapshot)
            -> (snapshot: WatchStationSnapshot, context: [String: Any], serializedBytes: Int)? {
            guard let context = try? WatchWire.applicationContext(candidate),
                  let plist = try? PropertyListSerialization.data(fromPropertyList: context, format: .binary, options: 0),
                  plist.count <= budget else {
                return nil
            }
            return (candidate, context, plist.count)
        }

        // Stage 0: Full snapshot.
        if let fitted = fit(snapshot) { return fitted }

        // Stage 1: Drop optional checked-in artwork bytes.
        var candidate = snapshot
        if candidate.checkedInArt != nil {
            candidate.checkedInArt = nil
            if let fitted = fit(candidate) { return fitted }
        }

        // Stage 2: Drop secondary endgame result badges.
        if candidate.results != nil {
            candidate.results = nil
            if let fitted = fit(candidate) { return fitted }
        }

        // Stage 3: Drop secondary event/double-drop timers, keeping Shiyu Defense and Deadly Assault deadlines.
        let coreTimers = candidate.timers.filter { !isEventTimer($0) }
        if coreTimers.count < candidate.timers.count {
            candidate = rebuilding(candidate, proxyName: candidate.proxyName, dailies: candidate.dailies,
                                   weeklies: candidate.weeklies, timers: coreTimers, results: nil, checkedInArt: nil)
            if let fitted = fit(candidate) { return fitted }
        }

        // Stage 4: Drop remaining timers from farthest deadline backwards.
        var remainingTimers = candidate.timers
        while !remainingTimers.isEmpty {
            remainingTimers.removeLast()
            candidate = rebuilding(candidate, proxyName: candidate.proxyName, dailies: candidate.dailies,
                                   weeklies: candidate.weeklies, timers: remainingTimers, results: nil, checkedInArt: nil)
            if let fitted = fit(candidate) { return fitted }
        }

        // Stage 5: Drop secondary weekly details and proxy name.
        let emptyWeeklies = WatchStationSnapshot.Weeklies(
            riduWeekly: nil, lostVoidBounty: nil, notoriousHuntClears: nil, weeklyResetsAt: nil
        )
        candidate = rebuilding(candidate, proxyName: nil, dailies: candidate.dailies,
                               weeklies: emptyWeeklies, timers: [], results: nil, checkedInArt: nil)
        if let fitted = fit(candidate) { return fitted }

        // Stage 6: Minimal heartbeat keeping battery, UID, region, revision, and sync time.
        candidate = rebuilding(candidate, proxyName: nil, dailies: nil,
                               weeklies: emptyWeeklies, timers: [], results: nil, checkedInArt: nil)
        return fit(candidate)
    }

    private func sendCurrent(force: Bool = false) {
        guard pairing.session.canReceive else { return }
        if let offer = station?.watchOffer {
            send(offer, force: force)
        } else {
            if let station, station.store != nil {
                let offer = station.currentWatchOffer
                if force || offer.snapshot.uid != published?.uid { send(offer, force: force) }
            } else if let published {
                sendContext(published, force: force)
            }
            // A launch the session caused itself: opening the archive is what produces the first snapshot.
            Task { [weak station] in await station?.openArchiveIfNeeded() }
        }
    }

    public func watchSessionReceived(_ command: WatchCommand) async -> WatchCommandResult {
        guard let station else { return .failed(message: "Open on iPhone") }
        switch command {
        case .legacyClaimDailyCheckIn:
            return .requiresPhone(reason: "Update Ridu Station on Watch")
        case .claimDailyCheckIn(let uid):
            let claim = await station.claimDailyCheckInForWatch(uid: uid)
            switch claim {
            case .claimed, .alreadyClaimed:
                guard station.inputs.uid == uid, station.inputs.account.isLinked else { return .accountMismatch }
                guard let signed = sendSigned(station) else { return .failed(message: "Sync with iPhone") }
                return claim == .claimed ? .claimed(signed) : .alreadyClaimed(signed)
            case .accountMismatch: return .accountMismatch
            case .requiresPhone(let reason): return .requiresPhone(reason: reason)
            case .failed(let message): return .failed(message: message)
            }
        }
    }

    /// HoYoLAB answered that today is signed; say so even if the read after the sign-in failed.
    private func sendSigned(_ station: PublicStation) -> WatchStationSnapshot? {
        var snapshot = WatchStationSnapshot.build(from: station.inputs)
        snapshot.dailies?.checkInSignedToday = true
        snapshot.dailies?.canClaimCheckIn = false
        return send(WatchOffer(snapshot: snapshot, eventsKnown: station.inputs.events != nil, isLinked: true), replying: true)
    }

    @discardableResult
    private func send(_ offer: WatchOffer, replying: Bool = false, force: Bool = false) -> WatchStationSnapshot? {
        guard let snapshotStore, replying || pairing.session.canReceive else { return nil }
        let previous = published ?? transport.flatMap { try? WatchWire.snapshot(in: $0.applicationContext) }
        var snapshot = offer.snapshot.keepingUnread(from: previous, eventsKnown: offer.eventsKnown,
                                                    preserveCheckIn: offer.isLinked)
        if let uid = snapshot.uid, snapshot.dailies?.checkInSignedToday == true, let station {
            if checkedInArt?.uid != uid {
                checkedInArt = (uid, WidgetLibrary(folder: station.services.storeFolder).watchArt(for: uid))
            }
            snapshot.checkedInArt = checkedInArt?.data
        }
        let rawSnapshot = snapshot
        if !force,
           let previous,
           let revision = previous.revision,
           let lastEvaluatedSnapshot,
           sentRevision == revision,
           rawSnapshot.hasSameContent(as: lastEvaluatedSnapshot) {
            return previous
        }
        snapshot.revision = (previous?.revision ?? 0) + 1
        let prepared = Self.preparedApplicationContext(for: snapshot, maxBytes: maxContextBytes)
        if let prepared {
            snapshot = prepared.snapshot
        } else {
            snapshot.checkedInArt = nil
        }
        let precomputed: (snapshot: WatchStationSnapshot, context: [String: Any], serializedBytes: Int)?
        if let previous, let revision = previous.revision, snapshot.hasSameContent(as: previous) {
            snapshot.revision = revision
            lastEvaluatedSnapshot = rawSnapshot
            if !force && sentRevision == revision {
                return snapshot
            }
            precomputed = nil
        } else {
            snapshot.revision = (previous?.revision ?? 0) + 1
            do {
                try snapshotStore.save(snapshot)
                published = snapshot
                lastEvaluatedSnapshot = rawSnapshot
            } catch {
                StationLog.record(.store(.watchSnapshotWriteFailed))
                pairing.lastError = error.localizedDescription
                return nil
            }
            precomputed = prepared
        }
        sendContext(snapshot, prepared: precomputed, force: force)
        return snapshot
    }

    @discardableResult
    private func sendContext(
        _ snapshot: WatchStationSnapshot,
        prepared precomputed: (snapshot: WatchStationSnapshot, context: [String: Any], serializedBytes: Int)? = nil,
        force: Bool = false
    ) -> Bool {
        guard let transport, pairing.session.canReceive else { return false }
        guard let prepared = precomputed ?? Self.preparedApplicationContext(for: snapshot, maxBytes: maxContextBytes) else {
            StationLog.record(.refresh(.watchSendFailed))
            pairing.lastError = WatchPayloadError.tooLarge(bytes: maxContextBytes + 1).localizedDescription
            return false
        }
        let payload = prepared.snapshot
        if !force {
            if let sentRevision, payload.revision != nil, payload.revision == sentRevision {
                return false
            }
            if let lastSentSnapshot, payload.hasSameContent(as: lastSentSnapshot) {
                sentRevision = payload.revision
                return false
            }
            if let existing = try? WatchWire.snapshot(in: transport.applicationContext),
               existing.revision == payload.revision,
               payload.hasSameContent(as: existing) {
                sentRevision = payload.revision
                lastSentSnapshot = payload
                pairing.lastError = nil
                return false
            }
        }
        do {
            try transport.updateApplicationContext(prepared.context)
            sentRevision = payload.revision
            lastSentSnapshot = payload
            pairing.lastSyncedAt = payload.syncedAt
            pairing.lastError = nil
            return true
        } catch {
            if Self.isBenignSessionStateError(error) {
                pairing.lastError = nil
                return false
            }
            StationLog.record(.refresh(.watchSendFailed))
            pairing.lastError = error.localizedDescription
            return false
        }
    }

    nonisolated private static func isEventTimer(_ deadline: WatchStationSnapshot.Deadline) -> Bool {
        switch deadline.kind {
        case .doubleDrop, .event: true
        case .shiyuDefense, .deadlyAssault: false
        }
    }

    nonisolated private static func rebuilding(
        _ snapshot: WatchStationSnapshot,
        proxyName: String?,
        dailies: WatchStationSnapshot.Dailies?,
        weeklies: WatchStationSnapshot.Weeklies,
        timers: [WatchStationSnapshot.Deadline],
        results: PublicWidgetSnapshot.Endgame?,
        checkedInArt: Data?
    ) -> WatchStationSnapshot {
        var copy = WatchStationSnapshot(
            syncedAt: snapshot.syncedAt,
            proxyName: proxyName,
            region: snapshot.region,
            themeAccent: snapshot.themeAccent,
            battery: snapshot.battery,
            dailies: dailies,
            weeklies: weeklies,
            timers: timers,
            uid: snapshot.uid,
            revision: snapshot.revision
        )
        copy.results = results
        copy.finishesUnlocked = snapshot.finishesUnlocked
        copy.checkedInArt = checkedInArt
        copy.isEstimate = snapshot.isEstimate
        return copy
    }

    nonisolated private static func isBenignSessionStateError(_ error: any Error) -> Bool {
        #if os(iOS)
        guard let wcError = error as? WCError else { return false }
        switch wcError.code {
        case .sessionNotSupported, .sessionMissingDelegate, .sessionNotActivated,
             .deviceNotPaired, .watchAppNotInstalled, .sessionInactive:
            return true
        default:
            return false
        }
        #else
        return false
        #endif
    }
}
