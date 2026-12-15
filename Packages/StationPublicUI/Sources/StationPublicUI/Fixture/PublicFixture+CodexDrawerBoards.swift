#if DEBUG
import StationCore
import StationDesignKit
import SwiftUI

struct CodexDrawerStateBoard: View {
    let board: String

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
                Text("Agent kit details").publicText(CodexSheetStyle.cardTitle)
            }
            state("1 · LOADING") {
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
            state("2 · READY") {
                VStack(alignment: .leading, spacing: 12) {
                    Text("KIT · FROM THE WIKI").publicText(CodexSheetStyle.kicker)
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
            state("3 · UNAVAILABLE") {
                CodexStatusRow(subject: "agent kit") {}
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
            loadingHalf("A · DRIVE DISC · DriveDiscInspectBoard.isLoading") {
                CodexDiscLoading(name: "Woodpecker Electro")
            }
            loadingHalf("B · STAGE BUFFS · companion.isLoadingCycle") {
                CodexBuffsLoading()
            }
        }
        .padding(16)
    }

    private func loadingHalf<Body: View>(_ title: String, @ViewBuilder content: () -> Body) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).publicText(CodexSheetStyle.kicker)
            content()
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
