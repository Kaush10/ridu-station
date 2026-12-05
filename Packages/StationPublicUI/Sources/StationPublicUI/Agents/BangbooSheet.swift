import StationCore
import StationDesignKit
import SwiftUI

/// Paper `1LEC-1`. Skills are left out: no source the app reads carries them.
struct BangbooSheet: View {
    let bangboo: Int
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        PublicSheet("Bangboo", size: .full) {
            if let board = BangbooBoard(station.inputs, bangboo: bangboo) {
                BangbooHero(board: board)
                if let attribute = board.attribute, !board.partners.isEmpty {
                    BangbooPartners(attribute: attribute, partners: board.partners) {
                        navigation.open(PublicLink(root: .agents,
                                                   extras: AgentsLinkOptions(list: .agents, attribute: attribute).extras))
                    }
                }
            } else {
                Text("This Bangboo isn't in your roster.").publicText(BuildStyle.body)
            }
        }
    }
}

struct BangbooHero: View {
    let board: BangbooBoard

    var body: some View {
        let bangboo = board.bangboo
        VStack(spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                AgentsPortrait(name: bangboo.name, art: bangboo.art, attribute: board.attribute, radius: 16, depth: .hero,
                               focus: UnitPoint(x: 0.5, y: 0.4), monogram: 110)
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: UnitPoint(x: 0.5, y: 0.55), endPoint: .bottom)
                    .clipShape(.rect(cornerRadius: 16))
                    .allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 2) {
                    ChromaticName(bangboo.name, size: 34)
                    Text([board.attribute?.rawValue, "Bangboo"].compactMap { $0 }.joined(separator: " "))
                        .publicText(BangbooStyle.heroDetail)
                }
                .padding(14)
                if let rarity = AgentsStyle.rarity(bangboo.rarity) { RarityLine(rarity).clipShape(.rect(cornerRadius: 16)) }
            }
            .frame(height: 250)
            HStack(spacing: 8) {
                BuildWell("Level") {
                    PublicFigure("\(bangboo.level)", style: BangbooStyle.figure)
                }
                BuildWell("Rank") {
                    HStack(spacing: 8) {
                        PublicFigure("R\(bangboo.rank)", style: BangbooStyle.figure)
                        HStack(spacing: 3) {
                            ForEach(0..<5, id: \.self) { index in
                                Rectangle().fill(index < bangboo.rank ? PublicColor.lampGreen : PublicColor.lampOff)
                                    .frame(width: 5, height: 9)
                            }
                        }
                        .accessibilityHidden(true)
                    }
                }
                BuildWell("Rarity") {
                    PublicFigure(bangboo.rarity?.rawValue ?? "–",
                                 style: BangbooStyle.figure.colored(bangboo.rarity == .s ? PublicColor.rankS : PublicColor.rankA))
                }
            }
        }
        .padding(EdgeInsets(top: 10, leading: 10, bottom: 12, trailing: 10))
        .background { BuildStyle.card.equatable() }
    }
}

struct BangbooPartners: View {
    let attribute: Attribute
    let partners: [AgentsBoard.Agent]
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                HStack(spacing: -8) {
                    ForEach(partners.prefix(3)) { agent in
                        AgentsPortrait(name: agent.name, art: agent.art, attribute: agent.attribute, radius: 14, depth: .strip,
                                       monogram: 11)
                            .frame(width: 28, height: 28)
                            .clipShape(Circle())
                            .overlay { Circle().stroke(PublicColor.unlit, lineWidth: 2) }
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(partners.count) \(attribute.rawValue) agent\(partners.count == 1 ? "" : "s") owned")
                        .publicText(BangbooStyle.rowTitle)
                    Text(ListFormatter.localizedString(byJoining: partners.prefix(3).map(\.name)))
                        .publicText(BangbooStyle.rowDetail).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").publicText(BangbooStyle.chevron)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 52)
            .background { PublicSurface.metalKey(shape: .rounded(16)).equatable() }
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(AgentsPressStyle())
        .padding(12)
        .background { BuildStyle.card.equatable() }
    }
}

enum BangbooStyle {
    static let heroDetail = PublicTextStyle(13, color: PublicColor.figureDim)
    static let figure = PublicTextStyle(22, .bold, expanded: true, tabular: true, maxScale: 1.2)
    static let rowTitle = PublicTextStyle(15, .medium)
    static let rowDetail = PublicTextStyle(12, color: PublicColor.muted)
    static let chevron = PublicTextStyle(13, .semibold, color: PublicColor.detail, maxScale: 1.2)
}
