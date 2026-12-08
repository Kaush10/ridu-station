import Foundation
import Observation
import StationCore
import WatchKit
import WidgetKit

/// The iPhone, as the Watch app reaches it.
protocol PhoneLink: AnyObject {
    func start(onSnapshot: @escaping @MainActor (WatchStationSnapshot) -> Void)
    /// Nil when the iPhone can't be reached.
    func send(_ command: WatchCommand) async -> WatchCommandResult?
}

/// Runs `WatchStationState` and carries out its effects: the App Group file, complication reloads and haptics.
@Observable
final class WatchStation {
    private(set) var state: WatchStationState
    @ObservationIgnored private let store: WatchSnapshotStore?
    @ObservationIgnored private let link: any PhoneLink

    init(store: WatchSnapshotStore?, link: any PhoneLink, restoresSaved: Bool = true) {
        self.store = store
        self.link = link
        state = WatchStationState(snapshot: restoresSaved ? store?.load() : nil)
        link.start { [weak self] snapshot in
            guard let self else { return }
            perform(state.receive(snapshot))
        }
    }

    static func launch() -> WatchStation {
        let store = WatchSnapshotStore(appGroupIdentifier: StationPublicStore.appGroupIdentifier(in: .main))
        #if DEBUG
        if let fixture = WatchFixture.requested {
            return WatchStation(store: store, link: FixtureLink(fixture), restoresSaved: false)
        }
        #endif
        return WatchStation(store: store, link: WCPhoneLink())
    }

    func claimDailyCheckIn(uid: GameUID) async {
        let requestID = UUID()
        guard state.startClaim(for: uid, at: Date(), requestID: requestID) else { return }
        let result = await link.send(.claimDailyCheckIn(uid: uid))
        perform(state.finishClaim(result, requestID: requestID))
    }

    private func perform(_ effects: [WatchStationState.Effect]) {
        for effect in effects {
            switch effect {
            case .persist(let snapshot):
                do {
                    try store?.save(snapshot)
                } catch {
                    StationLog.record(.store(.watchSnapshotWriteFailed))
                }
                WidgetCenter.shared.reloadAllTimelines()
            case .haptic(let success):
                WKInterfaceDevice.current().play(success ? .success : .failure)
            }
        }
    }
}
