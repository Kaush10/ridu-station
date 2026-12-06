import StationCore
import StationDesignKit
import SwiftUI

struct AgentsPortrait: View {
    let name: String
    let art: URL?
    var attribute: Attribute?
    var radius: CGFloat = PublicRadius.tile
    var depth: CRTDepth = .tile
    var focus = UnitPoint(x: 0.5, y: 0.3)
    var monogram: CGFloat = 26
    /// Pre-fetched art for offscreen share rendering where async image loading would stay empty.
    var image: Image?

    var body: some View {
        let tint = AgentsStyle.mark(attribute).tint
        let style = AgentsStyle.monogram(monogram)
        ZStack {
            LinearGradient(colors: [tint.opacity(0.34), PublicColor.artGround], startPoint: .top, endPoint: .bottom)
            Text(Self.monogram(name))
                .publicText(style, color: tint.mix(with: .white, by: 0.35).opacity(monogram > 60 ? 0.35 : 0.7))
                .minimumScaleFactor(0.4)
                .padding(6)
            if let image {
                GeometryReader { box in
                    image.resizable().scaledToFill()
                        .frame(width: box.size.width, height: box.size.height,
                               alignment: Alignment(horizontal: focus.x < 0.34 ? .leading : focus.x > 0.66 ? .trailing : .center,
                                                    vertical: focus.y < 0.34 ? .top : focus.y > 0.66 ? .bottom : .center))
                }
            } else if art != nil {
                PublicRemoteImage(art, focus: focus)
            }
        }
        .clipShape(.rect(cornerRadius: radius))
        .crtGlass(radius: radius, depth: depth)
        .background(PublicColor.artGround, in: .rect(cornerRadius: radius))
        .accessibilityHidden(true)
    }

    static func monogram(_ name: String) -> String {
        let words = name.split(separator: " ").filter { $0.first?.isLetter ?? false }
        guard words.count > 1 else { return String(name.prefix(2)) }
        return words.prefix(2).compactMap(\.first).map(String.init).joined()
    }
}

struct AgentsTile: View {
    let agent: AgentsBoard.Agent
    var note: String?

    var portrait: AgentsPortrait {
        AgentsPortrait(name: agent.name, art: agent.faceCard ?? agent.art, attribute: agent.attribute,
                       focus: agent.faceCard == nil ? .top : .center)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            portrait
                .overlay(alignment: .topTrailing) { AgentsAttributeMark(attribute: agent.attribute).padding(6) }
                .overlay(alignment: .bottom) {
                    if let rarity = AgentsStyle.rarity(agent.rarity) { RarityLine(rarity) }
                }
                .clipShape(.rect(cornerRadius: PublicRadius.tile))
                .aspectRatio(1, contentMode: .fit)
            Text(agent.name).publicText(PublicType.tileName).lineLimit(1).padding(.top, 7)
            HStack(spacing: 0) {
                if let note {
                    Text(note).publicText(AgentsStyle.tileNote).lineLimit(1)
                } else {
                    AgentsLevelDot()
                    PublicFigure(agent.level > 0 ? "\(agent.level)" : "–", unit: " · M\(agent.mindscape)",
                                 style: PublicType.figureMeta, unitStyle: PublicType.unitSmall)
                    Spacer(minLength: 2)
                    if let tier = agent.tier { PublicGrade(tier.rawValue, whisper: true).fixedSize().layoutPriority(1) }
                }
            }
            .frame(height: 17)
            .padding(.top, 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(AgentsFormat.accessibility(agent))
    }
}

struct AgentsLevelDot: View {
    var body: some View {
        Circle().fill(AgentsStyle.levelCells[0]).frame(width: 5, height: 5).padding(.trailing, 5)
            .accessibilityHidden(true)
    }
}

struct AgentsComingTile: View {
    let coming: AgentsBoard.Coming
    let opens: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AgentsPortrait(name: coming.name, art: coming.art, attribute: coming.attribute)
                .aspectRatio(1, contentMode: .fit)
                .opacity(AgentsStyle.comingDim)
            Text(coming.name).publicText(PublicType.tileName, color: PublicColor.detail).lineLimit(1).padding(.top, 7)
            Text(opens).publicText(AgentsStyle.comingNote).lineLimit(1).frame(height: 17, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

struct AgentsBangbooTile: View {
    let bangboo: AgentsBoard.Bangboo

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AgentsPortrait(name: bangboo.name, art: bangboo.art)
                .overlay(alignment: .bottom) {
                    if let rarity = AgentsStyle.rarity(bangboo.rarity) { RarityLine(rarity) }
                }
                .clipShape(.rect(cornerRadius: PublicRadius.tile))
                .aspectRatio(1, contentMode: .fit)
            Text(bangboo.name).publicText(PublicType.tileName).lineLimit(1).padding(.top, 7)
            HStack(spacing: 0) {
                AgentsLevelDot()
                PublicFigure("\(bangboo.level)", unit: " · R\(bangboo.rank)", style: PublicType.figureMeta,
                             unitStyle: PublicType.unitSmall)
            }
            .frame(height: 17, alignment: .leading)
            .padding(.top, 1)
        }
        .accessibilityElement(children: .combine)
    }
}

struct AgentsDiscGlyph: View {
    let set: String
    var size: CGFloat = 38

    var body: some View {
        let hue = Double(set.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 997 }) / 997
        let tint = AgentsStyle.discTint(hue)
        ZStack {
            Circle().fill(RadialGradient(colors: [tint.opacity(0.5), PublicColor.recess], center: .center,
                                         startRadius: 0, endRadius: size / 2))
            Circle().strokeBorder(tint.opacity(0.75), lineWidth: 1.5).padding(size * 0.14)
            Circle().strokeBorder(tint.opacity(0.35), lineWidth: 1).padding(size * 0.28)
            Circle().fill(PublicColor.ground).frame(width: size * 0.2, height: size * 0.2)
        }
        .frame(width: size, height: size)
        .overlay { Circle().strokeBorder(PublicColor.black, lineWidth: 1) }
        .accessibilityHidden(true)
    }
}
