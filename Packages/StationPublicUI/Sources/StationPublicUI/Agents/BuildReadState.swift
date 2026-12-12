import StationCore
import StationDesignKit
import SwiftUI

struct BuildReadErrorCard: View {
    let error: HoYoLABError
    let isReading: Bool
    var singleAgent = true
    let retry: () -> Void
    let present: (PublicSheetRoute) -> Void

    private var label: String {
        switch error {
        case .sessionExpired: "SESSION EXPIRED"
        case .captchaRequired: "VERIFICATION REQUIRED"
        case .chroniclePrivate: "CHRONICLE PRIVATE"
        case .rateLimited: "RATE LIMITED"
        case .offline: "OFFLINE"
        case .maintenance: "MAINTENANCE"
        case .httpError, .decodeError, .cancelled: "READ FAILED"
        }
    }

    var body: some View {
        let copy = AgentsFormat.buildsError(error, singleAgent: singleAgent)
        let transient = copy.action == .retry
        let busy = transient && isReading
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Circle().fill(transient ? PublicColor.muted : PublicColor.amber)
                    .frame(width: 7, height: 7)
                    .publicCastShadow(PublicColor.amber.opacity(transient ? 0 : 0.7), radius: 2.5, shape: .capsule)
                Text(label).fixedPublicFont(.lcd(10, .medium)).tracking(1)
                    .foregroundStyle(transient ? PublicColor.detail : PublicColor.amber)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    switch copy.action {
                    case .retry: retry()
                    case .signIn: present(.accountPage(.signIn))
                    case .verify, .openHoYoLAB: present(.accountPage(.verify))
                    }
                } label: {
                    Text(copy.actionTitle).opacity(busy ? 0 : 1)
                        .overlay { if busy { ProgressView().controlSize(.small) } }
                }
                .buttonStyle(.publicKey(.metal, compact: true, chromePress: true))
                .disabled(busy)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(copy.title).publicText(PublicTextStyle(17, .semibold))
                Text(copy.detail).publicText(PublicTextStyle(14, color: PublicColor.detail))
                    .lineSpacing(2).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(EdgeInsets(top: 10, leading: 16, bottom: 12, trailing: 14))
        .background(PublicColor.sidebarChamber.opacity(0.6), in: .rect(cornerRadius: PublicRadius.banner))
        .overlay { RoundedRectangle(cornerRadius: PublicRadius.banner).strokeBorder(PublicColor.white.opacity(0.08)) }
    }
}

struct BuildProgressLine: View {
    let board: BuildBoard
    let discs: Int
    let root: PublicRoot
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(discs)").publicText(PublicTextStyle(17, .heavy, expanded: true, color: PublicColor.dimMetal))
                    Text("of 6").publicText(PublicTextStyle(13, .semibold, expanded: true, color: PublicColor.muted))
                }
                HStack(spacing: 3) {
                    ForEach(DiscSlot.allCases, id: \.self) { slot in
                        RoundedRectangle(cornerRadius: PublicRadius.indicator)
                            .fill(board.slot(slot) == nil ? PublicColor.unlit : PublicColor.liveGreen)
                            .frame(height: 8)
                    }
                }
                .padding(.horizontal, 6).padding(.vertical, 5)
                .publicSurface(AgentSheetStyle.lcd(PublicRadius.iconWell))
                Text("NOT GRADED").fixedPublicFont(.lcd(10)).tracking(0.8).foregroundStyle(PublicColor.muted)
            }
            if let short = board.fourPieceShort, let set = board.sets.first {
                let count = [1: "One", 2: "Two", 3: "Three"][short.needs] ?? String(short.needs)
                Button {
                    navigation.present(.driveDisc(id: set.id, name: set.name), on: root)
                } label: {
                    HStack(spacing: 8) {
                        if let disc = station.inputs.catalog.discSets.first(where: { $0.id == set.id }) {
                            PublicRemoteImage(CodexArtwork.discFace(for: disc), fit: true).frame(width: 20, height: 20)
                        }
                        let keyword = Text(short.name).fontWeight(.semibold).foregroundStyle(PublicColor.text)
                        Text("\(count) more \(keyword) \(short.needs == 1 ? "disc turns" : "discs turn") on 4-piece")
                            .publicText(BuildStyle.body)
                    }
                }
                .buttonStyle(AgentsPressStyle())
            } else {
                Text(discs == 0 ? "Grades appear once \(board.agent.name) has discs on" : "The full grade shows once all six slots are filled.")
                    .publicText(BuildStyle.body)
            }
        }
        .padding(.horizontal, 2).padding(.top, 2)
    }
}

struct BuildUngradedLine: View {
    let board: BuildBoard
    let count: Int
    let pick: (DiscSlot) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Ungraded").publicText(PublicTextStyle(19, .heavy, tracking: -0.01, italic: true, color: PublicColor.muted))
                Text("\(count) DISC\(count == 1 ? "" : "S") OFF-STEP").fixedPublicFont(.lcd(10))
                    .tracking(0.8).foregroundStyle(PublicColor.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let slot = board.slots.first(where: \.isOffStep)?.slot {
                    Button { pick(slot) } label: {
                        Text("Slot \(slot.rawValue)").publicText(PublicTextStyle(15, .semibold, color: PublicColor.amber))
                    }
                    .buttonStyle(AgentsPressStyle())
                }
            }
            let name = Text(board.agent.name).fontWeight(.semibold).foregroundStyle(PublicColor.text)
            let reason = count == 1 ? "One disc doesn't" : "\(count) discs don't"
            Text("\(reason) match HoYoLAB's roll steps. Put \(name) in your in-game showcase to grade from exact rolls.")
                .publicText(BuildStyle.body).lineSpacing(1).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 2).padding(.top, 2)
    }
}
