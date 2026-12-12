import StationDesignKit
import SwiftUI

private struct LoadingBar: View {
    let fraction: CGFloat
    var height: CGFloat = 10
    var ink = PublicColor.recess

    var body: some View {
        GeometryReader { area in
            RoundedRectangle(cornerRadius: PublicRadius.loadingBar).fill(ink).frame(width: (area.size.width * fraction).rounded())
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct CodexDiscLoading: View {
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Circle().fill(PublicColor.recess).frame(width: 100, height: 100)
                    .padding(10).background(PublicColor.lcdGlass, in: .circle)
                VStack(alignment: .leading, spacing: 6) {
                    Text("DRIVE DISC").publicText(CodexSheetStyle.kicker)
                    Text(name).publicText(PublicTextStyle(22, .bold))
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("2-PIECE").publicText(CodexSheetStyle.kicker)
                LoadingBar(fraction: 0.88)
                Text("4-PIECE").publicText(CodexSheetStyle.kicker).padding(.top, 4)
                LoadingBar(fraction: 0.96)
                LoadingBar(fraction: 0.92)
                LoadingBar(fraction: 0.58)
            }
            .padding(14)
            .background(PublicColor.lcdGlass, in: .rect(cornerRadius: PublicRadius.drawerTile))
            CodexLoadingStatus(subject: "disc set")
        }
    }
}

struct CodexBuffsLoading: View {
    private let widths: [(CGFloat, CGFloat, CGFloat)] = [(0.46, 0.94, 0.70), (0.38, 0.90, 0.62), (0.52, 0.96, 0.48)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Stage buffs").publicText(PublicTextStyle(22, .bold))
                Spacer()
                LoadingBar(fraction: 1).frame(width: 96)
            }
            VStack(spacing: 0) {
                ForEach(widths.indices, id: \.self) { i in
                    if i > 0 { PublicColor.white.opacity(0.05).frame(height: 1) }
                    HStack(alignment: .top, spacing: 12) {
                        Circle().fill(PublicColor.recess).frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 8) {
                            LoadingBar(fraction: widths[i].0, height: 12, ink: Color(rgba: 0x1E2024FF))
                            LoadingBar(fraction: widths[i].1, height: 9)
                            LoadingBar(fraction: widths[i].2, height: 9)
                        }
                        .padding(.top, 2)
                    }
                    .padding(.vertical, 12)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 4)
            .background(PublicColor.lcdGlass, in: .rect(cornerRadius: PublicRadius.drawerTile))
            CodexLoadingStatus(subject: "stage buffs")
        }
    }
}
