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
    private var latest: WatchOffer?
    private var sent: WatchStationSnapshot?

    init(transport: (any WatchSessionTransport)?) {
        self.transport = transport
    }

    /// Activates at launch, not at first appearance: a message from the Watch can launch the app in the background.
    func start(_ station: PublicStation) {
        guard let transport else { return }
        self.station = station
        pairing.isSupported = true
        transport.activate(handler: self)
        let offers = Observations<WatchOffer?, Never>.untilFinished { [weak station] in
            guard let station else { return .finish }
            return .next(station.watchOffer)
        }
        Task { [weak self] in
            for await offer in offers {
                if let offer { self?.send(offer) }
            }
        }
    }

    /// Rebuilds the snapshot and sends it even when the Watch already has the same content.
    public func syncNow() {
        sent = nil
        if let offer = station?.watchOffer ?? latest {
            send(offer)
        } else {
            Task { [weak station] in await station?.openArchiveIfNeeded() }
        }
    }

    public func watchSessionChanged(_ status: WatchSessionStatus, error: String?) {
        pairing.session = status
        pairing.lastError = error
        guard status.canReceive else {
            sent = nil
            return
        }
        if let latest {
            send(latest)
        } else {
            // A launch the session caused itself: opening the archive is what produces the first snapshot.
            Task { [weak station] in await station?.openArchiveIfNeeded() }
        }
    }

    public func watchSessionReceived(_ command: WatchCommand) async -> WatchCommandResult {
        guard let station else { return .failed(message: "Open on iPhone") }
        switch command {
        case .claimDailyCheckIn:
            switch await station.claimDailyCheckInForWatch() {
            case .claimed: return .claimed(sendSigned(station))
            case .alreadyClaimed: return .alreadyClaimed(sendSigned(station))
            case .requiresPhone(let reason): return .requiresPhone(reason: reason)
            case .failed(let message): return .failed(message: message)
            }
        }
    }

    /// HoYoLAB answered that today is signed; say so even if the read after the sign-in failed.
    private func sendSigned(_ station: PublicStation) -> WatchStationSnapshot {
        var snapshot = WatchStationSnapshot.build(from: station.inputs)
        snapshot.dailies?.checkInSignedToday = true
        snapshot.dailies?.canClaimCheckIn = false
        let offer = WatchOffer(snapshot: snapshot, eventsKnown: station.inputs.events != nil)
        send(offer)
        return completed(offer)
    }

    private func completed(_ offer: WatchOffer) -> WatchStationSnapshot {
        let previous = sent ?? transport.flatMap { try? WatchWire.snapshot(in: $0.applicationContext) }
        return offer.snapshot.keepingUnread(from: previous, eventsKnown: offer.eventsKnown)
    }

    private func send(_ offer: WatchOffer) {
        latest = offer
        guard let transport, pairing.session.canReceive else { return }
        let snapshot = completed(offer)
        if let sent, snapshot.hasSameContent(as: sent) { return }
        do {
            try transport.updateApplicationContext(WatchWire.applicationContext(snapshot))
            sent = snapshot
            pairing.lastSyncedAt = snapshot.syncedAt
            pairing.lastError = nil
        } catch {
            StationDiagnostics.background.error("Could not send the station to Apple Watch")
            pairing.lastError = error.localizedDescription
        }
    }
}
