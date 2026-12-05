import StationCore
import StationDesignKit
import SwiftUI

struct AgentsInstrument: View {
    let board: AgentsBoard
    @Binding var face: AgentsHeadFace
    let expanded: Bool
    var openDomains: () -> Void = {}
    @State private var faceTouches = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AgentsCountRow(board: board)
            if !board.agents.isEmpty {
                AgentsMeter(board: board, face: face)
                AgentsLegend(board: board, face: face)
                Picker("Meter", selection: Binding(get: { face }, set: { face = $0; faceTouches += 1 })) {
                    ForEach(AgentsHeadFace.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
                .sensoryFeedback(PublicHaptics.segment, trigger: faceTouches)
            }
            if expanded {
                AgentsWells(board: board).padding(.top, 4)
                if !board.agents.isEmpty { AgentsReadiness(board: board) }
                AgentsDomainsRow(board: board, action: openDomains)
            }
        }
        .padding(EdgeInsets(top: 18, leading: PublicMetric.gutter, bottom: 4, trailing: PublicMetric.gutter))
        .animation(PublicMotion.unlessReduced(PublicMotion.fill, reduceMotion), value: face)
    }
}

private struct AgentsCountRow: View {
    let board: AgentsBoard

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if board.source == .none {
                PublicFigure("\(board.kits.count)", style: AgentsStyle.count)
                Text("agent kits").publicText(AgentsStyle.countUnit)
            } else {
                PublicFigure("\(board.count)", style: AgentsStyle.count)
                Text(board.source == .showcase ? "in showcase" : "agents").publicText(AgentsStyle.countUnit)
            }
            Spacer(minLength: 8)
            if let tier = board.averageTier {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Avg build").publicText(AgentsStyle.averageLabel)
                    Text(tier.rawValue).publicText(AgentsStyle.averageTier).contentTransition(.numericText())
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct AgentsMeter: View {
    let board: AgentsBoard
    let face: AgentsHeadFace

    var body: some View {
        let colors = face == .levels
            ? AgentsFormat.levelCells(board).map { AgentsStyle.levelCells[$0] }
            : AgentsFormat.gradeCells(board).map(AgentsStyle.tierCell)
        HStack(spacing: 2) {
            ForEach(colors.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: PublicRadius.indicator).fill(colors[index]).frame(maxWidth: .infinity)
            }
        }
        .frame(height: 14)
        .padding(EdgeInsets(top: 8, leading: 9, bottom: 8, trailing: 9))
        .background { PublicSurface.well(radius: 13).equatable() }
        .accessibilityHidden(true)
    }
}

private struct AgentsLegend: View {
    let board: AgentsBoard
    let face: AgentsHeadFace

    var body: some View {
        Group {
            switch face {
            case .levels:
                HStack(spacing: 18) {
                    ForEach(AgentsFormat.levelLegend(board), id: \.self) { entry in
                        item(entry.figure, entry.label, AgentsStyle.levelLegend[entry.cell], ring: false)
                    }
                }
            case .grades:
                AgentsFlow(spacing: 6, lineSpacing: 6) {
                    ForEach(AgentsFormat.gradeLegend(board), id: \.label) { entry in
                        item(entry.figure, entry.label, AgentsStyle.tierCell(entry.tier), ring: entry.tier == nil)
                    }
                }
            }
        }
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func item(_ figure: Int, _ label: String, _ color: Color, ring: Bool) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: PublicRadius.indicator).fill(color).frame(width: 8, height: 8)
                .overlay { if ring { RoundedRectangle(cornerRadius: PublicRadius.indicator).strokeBorder(Color(rgba: 0xFFFFFF14), lineWidth: 1) } }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(figure)").publicText(AgentsStyle.legendFigure)
                Text(label).publicText(AgentsStyle.legendLabel)
            }
            .lineLimit(1)
            .fixedSize()
        }
    }
}

private struct AgentsWells: View {
    let board: AgentsBoard

    var body: some View {
        HStack(spacing: 8) {
            well("S-rank", board.source == .none ? nil : board.count(of: Rarity.s), tick: PublicColor.rankS)
            well("A-rank", board.source == .none ? nil : board.count(of: Rarity.a), tick: PublicColor.rankA)
            well("Bangboos", board.bangboos.isEmpty ? nil : board.bangboos.count, tick: nil)
        }
    }

    private func well(_ label: String, _ figure: Int?, tick: Color?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let tick { Capsule().fill(tick).frame(width: 12, height: 3) }
                Text(label).publicText(AgentsStyle.wellLabel).lineLimit(1)
            }
            PublicFigure(figure.map(String.init) ?? "–", style: AgentsStyle.wellFigure)
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 11, trailing: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { PublicSurface.well(radius: 14).equatable() }
        .accessibilityElement(children: .combine)
    }
}

private struct AgentsReadiness: View {
    let board: AgentsBoard

    var body: some View {
        VStack(spacing: 10) {
            row("Full 6-disc builds", board.fullBuilds, of: " of \(board.count)")
            if board.signatureEngines.of > 0 {
                row("Signature W-Engines", board.signatureEngines.count, of: " of \(board.signatureEngines.of) S")
            }
            if let core = board.coreSkillF { row("Core skill F", core.count, of: " of \(core.of)") }
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
        .background { PublicSurface.well(radius: 16).equatable() }
    }

    private func row(_ title: String, _ figure: Int, of: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).publicText(AgentsStyle.readinessTitle).lineLimit(1)
            Spacer(minLength: 8)
            PublicFigure("\(figure)", unit: of, style: AgentsStyle.readinessFigure, unitStyle: AgentsStyle.readinessUnit)
        }
        .accessibilityElement(children: .combine)
    }
}

struct AgentsDomainsRow: View {
    let board: AgentsBoard
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                HStack(spacing: -4) {
                    ForEach((board.domain?.sets ?? []).prefix(2), id: \.id) { AgentsDiscGlyph(set: $0.name) }
                }
                .padding(4)
                .frame(minWidth: 46, minHeight: 46)
                .background { AgentsStyle.discPair.equatable() }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Disc domains").publicText(AgentsStyle.rowTitle)
                    Text(AgentsFormat.domainDetail(board.domain, starred: board.starred.count))
                        .publicText(AgentsStyle.rowDetail).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").publicText(PublicTextStyle(15, .semibold, color: PublicColor.detail, maxScale: 1.2))
            }
            .padding(EdgeInsets(top: 9, leading: 10, bottom: 9, trailing: 14))
            .frame(minHeight: 64)
            .background { AgentsStyle.domainRow.equatable() }
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(AgentsPressStyle())
    }
}

struct AgentsPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.publicPressed(configuration.isPressed)
    }
}

struct AgentsFlow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat, height: CGFloat)] = []
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if let last = rows.last, last.width + spacing + size.width <= width {
                rows[rows.count - 1] = (last.items + [index], last.width + spacing + size.width, max(last.height, size.height))
            } else {
                rows.append(([index], size.width, size.height))
            }
        }
        return rows
    }
}
