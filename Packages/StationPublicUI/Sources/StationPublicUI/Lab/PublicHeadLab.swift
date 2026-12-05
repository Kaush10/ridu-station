#if DEBUG
import StationDesignKit
import SwiftUI

struct PublicHeadLab: View {
    @State private var navigation = PublicNavigation()
    @State private var lip = LipTone.amber
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let wordmark = BrushWordmark.Name.today
        PublicHead(detent: navigation.detentBinding(for: .today), lip: lip, readout: "BAT 182/240", title: wordmark.title) {
            BrushWordmark(wordmark)
        } medium: {
            instrument(history: false)
        } expanded: {
            instrument(history: true)
        } content: {
            VStack(alignment: .leading, spacing: 30) {
                section("Needs you", rows: ["Deadly Assault", "Shiyu Defense", "Ridu Weekly"])
                section("This week", rows: ["Notorious Hunt", "Expert Challenge", "Hollow Zero", "Coffee", "Scratch card"])
                section("Active now", rows: ["All-New Program", "Tea Party!", "Area Patrol 2×", "Unbelievable Heart!"])
                section("Later", rows: ["Maximum Decibels", "Surprises", "Combat Simulation 2×"])
            }
            .padding(EdgeInsets(top: 26, leading: PublicMetric.gutter, bottom: 40, trailing: PublicMetric.gutter))
        }
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button("Back", systemImage: "sidebar.left") { dismiss() }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu("Lip", systemImage: "bolt.fill") {
                    Picker("Lip", selection: $lip) {
                        ForEach(LipTone.allCases, id: \.self) { Text($0.accessibilityLabel).tag($0) }
                    }
                }
            }
        }
    }

    private func instrument(history: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 10) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("BATTERY").publicText(PublicType.kicker)
                        PublicFigure("182", unit: " of 240", style: PublicType.figureHero, unitStyle: PublicType.unitLarge)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        HStack(spacing: 7) {
                            Circle().fill(PublicColor.lampGreen).frame(width: 7, height: 7)
                            Text("+1 in 6:00").publicText(PublicTextStyle(15, .semibold, tabular: true))
                        }
                        Text("Full at 3:29 PM").publicText(PublicTextStyle(13, tabular: true, color: PublicColor.muted))
                    }
                    .padding(.bottom, 6)
                }
                .padding(.horizontal, 4)
                CellMeter(value: 182, capacity: 240)
            }
            .padding(EdgeInsets(top: 14, leading: 16, bottom: 0, trailing: 16))
            PublicBulbs(PublicKitSamples.bulbs)
                .padding(EdgeInsets(top: 16, leading: 18, bottom: 0, trailing: 18))
            HStack(spacing: 6) {
                Image(systemName: "ticket.fill").fixedPublicFont(.symbol(11)).foregroundStyle(PublicColor.muted)
                Text("Inter-Knot Pass · 18d left").publicText(PublicTextStyle(12, tabular: true, color: PublicColor.muted))
            }
            .padding(EdgeInsets(top: 10, leading: 18, bottom: 0, trailing: 20))
            if history {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Text("PLAY HISTORY").publicText(PublicType.kicker)
                        Text("27 weeks").publicText(PublicType.muted)
                    }
                    .padding(.horizontal, 4)
                    ActivityGrid(months: PublicKitSamples.activity(weeks: 27, style: .calendar), style: .calendar)
                    ActivityLegend()
                }
                .padding(EdgeInsets(top: 18, leading: 16, bottom: 0, trailing: 16))
            } else {
                ActivityGrid(months: PublicKitSamples.activity(weeks: 18, style: .strip))
                    .padding(EdgeInsets(top: 14, leading: 16, bottom: 0, trailing: 16))
            }
        }
    }

    private func section(_ title: String, rows: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).publicText(PublicType.sectionHeader).padding(.horizontal, 4)
            PublicSlab(padding: EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16)) {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        if index > 0 { Rectangle().fill(PublicColor.hairline).frame(height: 1) }
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row).publicText(PublicType.rowTitle)
                                Text("Closes in \(index + 2)d").publicText(PublicType.detail)
                            }
                            Spacer()
                            PublicFigure("\(index * 3 + 1)", unit: "d", style: PublicType.figureCard, unitStyle: PublicType.unitSmall)
                        }
                        .frame(height: 66)
                    }
                }
            }
        }
    }
}
#endif
