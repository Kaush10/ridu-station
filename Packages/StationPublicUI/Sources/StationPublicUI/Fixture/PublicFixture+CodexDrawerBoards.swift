#if DEBUG
import StationCore
import StationDesignKit
import SwiftUI

struct CodexDrawerStateBoard: View {
    let board: String
    @Environment(PublicStation.self) private var station

    var body: some View {
        StationDrawer(.workspace, layout: .plain) {
            ScrollView {
                if board == "07.8" {
                    kitStates
                } else {
                    loadingHalves
                }
            }
            .scrollIndicators(.hidden)
        }
        .accessibilityIdentifier("codexFixture.board.\(board)")
    }

    private var kitStates: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("07.8 · KIT TEXT STATES · SAME SLOT IN 07.5 / 07.6, 04.5 AND 07.3 / 07.4")
                    .publicText(CodexSheetStyle.kicker)
                Text("What the kit shows before the wiki answers").publicText(CodexSheetStyle.cardTitle)
            }
            state("1 · LOADING · FIRST OPEN, NOTHING SAVED") {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("KIT · FROM THE WIKI").publicText(CodexSheetStyle.kicker)
                        Spacer()
                        Text("Loading agent kit…").publicText(CodexStyle.muted)
                    }
                    ForEach(["BASIC", "SPECIAL", "CORE"], id: \.self) { label in
                        HStack(spacing: 12) {
                            Text(label)
                                .publicText(CodexSheetStyle.kicker)
                                .frame(width: 84, alignment: .leading)
                            CodexLoadingRows(widths: [0.8, 0.62])
                        }
                    }
                }
                .codexCard()
            }
            state("2 · SAVED REFERENCE · WIKI SLOW OR DOWN, CACHE SHOWN") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("KIT · FROM THE WIKI").publicText(CodexSheetStyle.kicker)
                        Spacer()
                        let date = PublicFixture.at(day: 3, hour: 21, minute: 40)
                        Text(CodexSheetStyle.savedReference(date, region: station.inputs.region)).publicText(CodexStyle.muted)
                    }
                    EndgameHairline()
                    HStack(spacing: 12) {
                        Image(systemName: "circle.circle").publicText(PublicTextStyle(22, color: PublicColor.figureDim))
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text("Basic Attack").publicText(PublicType.rowTitle)
                                Spacer()
                                Text("4 · Lv 12").publicText(CodexStyle.muted)
                            }
                            Text("Cirrus Strike · Ink-Veil Cloud Coalescence · Auric Array · Qingming Guard")
                                .publicText(CodexStyle.muted)
                        }
                    }
                }
                .codexCard()
            }
            state("3 · OFFLINE · NO NETWORK, NOTHING SAVED") {
                CodexUnreadCard(heading: "KIT · FROM THE WIKI", subject: "agent kit", loading: false, offline: true)
            }
            state("4 · UNAVAILABLE · ONLINE, THE WIKI FAILED") {
                CodexUnreadCard(heading: "KIT · FROM THE WIKI", subject: "agent kit", loading: false, offline: false) {}
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 24)
        .padding(.bottom, 32)
        .publicSurface(CodexSheetStyle.flat(PublicColor.slabTop, shape: .rounded(0)))
    }

    private func state<Body: View>(_ label: String, @ViewBuilder content: () -> Body) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).publicText(CodexSheetStyle.kicker, color: PublicColor.text)
            content()
        }
    }

    private var loadingHalves: some View {
        VStack(spacing: 16) {
            loadingHalf("A · DRIVE DISC · DriveDiscInspectBoard.isLoading", subject: "disc set") {
                HStack(spacing: 16) {
                    Color.clear.frame(width: 120, height: 120)
                        .publicSurface(CodexSheetStyle.flat(PublicColor.lcdGlass, shape: .capsule))
                    VStack(alignment: .leading, spacing: 6) {
                        Text("DRIVE DISC").publicText(CodexSheetStyle.kicker)
                        Text("Woodpecker Electro").publicText(PublicTextStyle(22, .bold))
                    }
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("2-PIECE").publicText(CodexSheetStyle.kicker)
                    CodexLoadingRows(widths: [0.52])
                    Text("4-PIECE").publicText(CodexSheetStyle.kicker)
                    CodexLoadingRows(widths: [0.92, 0.8])
                }
                .padding(14)
                .publicSurface(CodexSheetStyle.flat(PublicColor.lcdGlass, shape: .rounded(PublicRadius.drawerTile)))
            }
            loadingHalf("B · STAGE BUFFS · companion.isLoadingCycle", subject: "stage buffs") {
                HStack {
                    Text("Stage buffs").publicText(PublicTextStyle(22, .bold))
                    Spacer()
                    CodexLoadingRows(widths: [1]).frame(width: 80, height: 8)
                }
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { index in
                        if index > 0 { EndgameHairline() }
                        HStack(alignment: .top, spacing: 12) {
                            Color.clear.frame(width: 32, height: 32)
                                .publicSurface(CodexSheetStyle.flat(PublicColor.recess, shape: .rounded(PublicRadius.iconWell)))
                            CodexLoadingRows(widths: [0.46, 1, 0.78])
                        }
                        .padding(.vertical, 12)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .publicSurface(CodexSheetStyle.flat(PublicColor.lcdGlass, shape: .rounded(PublicRadius.drawerTile)))
            }
        }
        .padding(16)
    }

    private func loadingHalf<Body: View>(_ title: String, subject: String, @ViewBuilder content: () -> Body) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).publicText(CodexSheetStyle.kicker)
            content()
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Loading \(subject)...").publicText(CodexStyle.detail)
            }
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, 16)
        .padding(.top, 22)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(CodexSheetStyle.flat(PublicColor.tabFrameBottom.opacity(0.9), shape: .rounded(44)))
        .overlay(alignment: .top) {
            PublicColor.white.opacity(0.3).clipShape(Capsule()).frame(width: 36, height: 5).padding(.top, 6)
        }
    }
}
#endif
