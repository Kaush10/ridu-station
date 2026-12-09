import CoreGraphics
import Foundation
import StationCore
import StationDesignKit
import SwiftUI

/// The daily pass claim ceremony's bookkeeping. Once a game day, after the pass is claimed in game, the first time
/// Today shows pass mode the ticket gets its moment: drawn out from under the deck when the stub is tapped, or out of
/// nowhere when the deck is already in pass mode. While the ceremony holds the ticket, the deck leaves its slot empty.
@MainActor @Observable final class TodayClaimStage {
    enum Entry: Equatable {
        /// Tapped from battery mode: the ticket slides out from under the deck.
        case drawn
        /// Pass mode was already showing: the ticket arrives from nowhere.
        case fromNowhere
    }

    /// Where the deck's parts stand on screen, in global coordinates. The deck writes these as it lays out; only a
    /// ceremony starting reads them, so they don't redraw anything.
    struct Frames {
        var slot: CGRect = .null
        var stub: CGRect = .null
        var slab: CGRect = .null
    }

    @ObservationIgnored var frames = Frames()
    /// True from the moment the ceremony starts until the ticket lands in its slot.
    private(set) var holdsTicket = false
    /// Counts landings, so the deck can take each hit.
    private(set) var landings = 0
    private var playedDay: Int?
    @ObservationIgnored private var scene: UUID?
    @ObservationIgnored private weak var stage: PublicStage?
    @ObservationIgnored private let defaults: UserDefaults
    // Debug overrides, which stay false in release. Both are observed: once spent, the deck redraws and shows its
    // ticket again, even when the ceremony couldn't start.
    /// `-TodayClaimCeremony YES` plays the ceremony once per launch, whatever today's claim says.
    private var forced = false
    /// With Ceremony Lab's replay switch on, the ceremony has played on this visit to pass mode.
    private var replaySpent = false
    #if DEBUG
    /// Ceremony Lab's switch: play the ceremony on every visit to pass mode, whatever today's claim says.
    static let replayKey = "TodayClaimCeremonyReplays"
    /// Ceremony Lab's Replay Once button: play the ceremony on the next visit to pass mode, then go back to normal.
    static let onceKey = "TodayClaimCeremonyOnce"
    #endif

    static let playedKey = "today.passClaimCeremonyDay"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        playedDay = defaults.object(forKey: Self.playedKey) as? Int
        #if DEBUG
        forced = defaults.bool(forKey: "TodayClaimCeremony")
        #endif
    }

    /// Today's pass is claimed in game and its ceremony hasn't played yet.
    func isDue(_ pass: TodayPass) -> Bool {
        guard !holdsTicket else { return false }
        #if DEBUG
        if defaults.bool(forKey: Self.replayKey) { return !replaySpent }
        if forced || defaults.bool(forKey: Self.onceKey) { return true }
        #endif
        return pass.projection.claimToday == .claimed && playedDay != pass.projection.today.index
    }

    func frameReporter(for pass: TodayPass?, on stage: PublicStage?) -> TodayClaimStage? {
        guard let pass, stage != nil, isDue(pass) else { return nil }
        return self
    }

    /// Puts the ceremony on `stage`, marking today played so it can't repeat. Without a stage, or with no deck frames
    /// to fly between, it only marks the day.
    func begin(_ entry: Entry, pass: TodayPass, art: CGImage?, typography: any StationTypography,
               reduceMotion: Bool, on stage: PublicStage?) {
        markPlayed(pass)
        guard let stage, !frames.slot.isNull, entry == .fromNowhere || !frames.stub.isNull else { return }
        holdsTicket = true
        let ceremony = TodayClaimCeremony(stage: self, entry: entry, pass: pass, art: art, frames: frames,
                                          reduceMotion: reduceMotion)
            .environment(\.stationTypography, typography)
        scene = stage.present(ceremony)
        self.stage = stage
    }

    /// The ticket is in its slot: the deck shows its own again, takes the hit, and the stage clears.
    func land() {
        guard holdsTicket else { return }
        holdsTicket = false
        landings += 1
        if let scene { stage?.dismiss(scene) }
        scene = nil
    }

    /// The deck went back to battery or Today closed: with the replay switch on, the next visit plays again.
    func rearm() {
        #if DEBUG
        replaySpent = false
        #endif
    }

    private func markPlayed(_ pass: TodayPass) {
        #if DEBUG
        forced = false
        replaySpent = true
        defaults.removeObject(forKey: Self.onceKey)
        #endif
        playedDay = pass.projection.today.index
        defaults.set(pass.projection.today.index, forKey: Self.playedKey)
    }
}

extension EnvironmentValues {
    @Entry var todayClaim: TodayClaimStage?
}
