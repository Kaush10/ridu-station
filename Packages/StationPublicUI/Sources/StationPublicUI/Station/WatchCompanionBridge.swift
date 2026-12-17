import Foundation
import Observation
import StationCore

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
    public let pairing = WatchPairingState()

    private let transport: (any WatchSessionTransport)?
    private weak var station: PublicStation?
    private var snapshotStore: WatchSnapshotStore?
    private var published: WatchStationSnapshot?
    private var sentRevision: UInt64?

    init(transport: (any WatchSessionTransport)?) {
        self.transport = transport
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
                if let offer = self?.station?.watchOffer { self?.send(offer) }
            }
        }
    }

    /// Rebuilds the snapshot and sends it even when the Watch already has the same content.
    public func syncNow() {
        sentRevision = nil
        sendCurrent()
    }

    public func watchSessionChanged(_ status: WatchSessionStatus, error: String?) {
        pairing.session = status
        pairing.lastError = error
        guard status.canReceive else {
            sentRevision = nil
            return
        }
        sendCurrent()
    }

    func syncSelection() {
        if let offer = station?.currentWatchOffer { send(offer) }
    }

    private func sendCurrent() {
        guard pairing.session.canReceive else { return }
        if let offer = station?.watchOffer {
            send(offer)
        } else {
            if let station, station.store != nil {
                let offer = station.currentWatchOffer
                if offer.snapshot.uid != published?.uid { send(offer) }
            } else if let published {
                sendContext(published)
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
    private func send(_ offer: WatchOffer, replying: Bool = false) -> WatchStationSnapshot? {
        guard let snapshotStore, replying || pairing.session.canReceive else { return nil }
        let previous = published ?? transport.flatMap { try? WatchWire.snapshot(in: $0.applicationContext) }
        var snapshot = offer.snapshot.keepingUnread(from: previous, eventsKnown: offer.eventsKnown,
                                                    preserveCheckIn: offer.isLinked)
        if let uid = snapshot.uid, snapshot.dailies?.checkInSignedToday == true, let station {
            let library = WidgetLibrary(folder: station.services.storeFolder)
            snapshot.checkedInArt = library.watchArt(for: uid)
            if snapshot.checkedInArt != nil {
                snapshot.revision = (previous?.revision ?? 0) + 1
                if (try? WatchWire.applicationContext(snapshot)) == nil { snapshot.checkedInArt = nil }
            }
        }
        if let previous, let revision = previous.revision, snapshot.hasSameContent(as: previous) {
            snapshot.revision = revision
        } else {
            snapshot.revision = (previous?.revision ?? 0) + 1
            do {
                try snapshotStore.save(snapshot)
                published = snapshot
            } catch {
                StationLog.record(.store(.watchSnapshotWriteFailed))
                pairing.lastError = error.localizedDescription
                return nil
            }
        }
        sendContext(snapshot)
        return snapshot
    }

    private func sendContext(_ snapshot: WatchStationSnapshot) {
        guard let transport, pairing.session.canReceive, snapshot.revision != sentRevision else { return }
        do {
            try transport.updateApplicationContext(WatchWire.applicationContext(snapshot))
            sentRevision = snapshot.revision
            pairing.lastSyncedAt = snapshot.syncedAt
            pairing.lastError = nil
        } catch {
            StationLog.record(.refresh(.watchSendFailed))
            pairing.lastError = error.localizedDescription
        }
    }
}
