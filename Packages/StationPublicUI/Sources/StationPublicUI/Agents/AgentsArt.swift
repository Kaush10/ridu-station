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
    /// A7 framing for an agent portrait. Without it the art keeps the `focus` crop.
    var framing: AgentArtFraming?

    var body: some View {
        let tint = Attribute.tint(attribute)
        ZStack {
            LinearGradient(colors: [tint.opacity(0.34), PublicColor.artGround], startPoint: .top, endPoint: .bottom)
            if let framing, art != nil, image == nil {
                PublicFramedImage(art, framing: framing.cacheName, live: framing.isMorphing) {
                    framing.place(image: $0, frame: $1)
                } placeholder: {
                    initials(tint)
                }
            } else {
                initials(tint)
            }
            if let image {
                GeometryReader { box in
                    image.resizable().scaledToFill()
                        .frame(width: box.size.width, height: box.size.height,
                               alignment: Alignment(horizontal: focus.x < 0.34 ? .leading : focus.x > 0.66 ? .trailing : .center,
                                                    vertical: focus.y < 0.34 ? .top : focus.y > 0.66 ? .bottom : .center))
                }
            } else if art != nil, framing == nil {
                PublicRemoteImage(art, focus: focus)
            }
        }
        .clipShape(.rect(cornerRadius: radius))
        .crtGlass(radius: radius, depth: depth)
        .background(PublicColor.artGround, in: .rect(cornerRadius: radius))
        .accessibilityHidden(true)
    }

    private func initials(_ tint: Color) -> some View {
        Text(Self.monogram(name))
            .publicText(AgentsStyle.monogram(monogram),
                        color: tint.mix(with: .white, by: 0.35).opacity(monogram > 60 ? 0.35 : 0.7))
            .minimumScaleFactor(0.4)
            .padding(6)
    }

    static func monogram(_ name: String) -> String {
        let words = name.split(separator: " ").filter { $0.first?.isLetter ?? false }
        guard words.count > 1 else { return String(name.prefix(2)) }
        return words.prefix(2).compactMap(\.first).map(String.init).joined()
    }
}

/// One line at the default size. Above it, one line per word, shrinking rather than breaking a word.
private struct AgentsTileName: View {
    let name: String
    var color: Color?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isLarge = typeSize > .large
        Text(name)
            .publicText(PublicType.tileName, color: color)
            .lineLimit(isLarge ? name.split(separator: " ").count : 1)
            .minimumScaleFactor(isLarge ? 0.7 : 1)
    }
}

struct AgentsTile: View {
    let agent: AgentsBoard.Agent
    var note: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var portrait: AgentsPortrait {
        AgentsPortrait(name: agent.name, art: agent.art, attribute: agent.attribute,
                       framing: AgentArtFraming(agent.face, role: .tile))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            portrait
                .overlay(alignment: .topTrailing) {
                    AgentsAttributeMark(attribute: agent.attribute, sub: agent.subAttribute).padding(6)
                }
                .overlay(alignment: .bottom) {
                    if let rarity = AgentsStyle.rarity(agent.rarity) { RarityLine(rarity) }
                }
                .clipShape(.rect(cornerRadius: PublicRadius.tile))
                .aspectRatio(1, contentMode: .fit)
            AgentsTileName(name: agent.name).padding(.top, 7)
            footer
                .frame(minHeight: 17)
                .padding(.top, 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(AgentsFormat.accessibility(agent))
    }

    @ViewBuilder private var footer: some View {
        if let note {
            HStack(spacing: 0) { Text(note).publicText(AgentsStyle.tileNote).publicLineLimit() }
        } else if typeSize.publicStacks {
            VStack(alignment: .leading, spacing: 2) {
                level
                grade
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 0) {
                level
                Spacer(minLength: 2)
                grade
            }
        }
    }

    private var level: some View {
        HStack(spacing: 0) {
            AgentsLevelDot()
            PublicFigure(agent.level > 0 ? "\(agent.level)" : "–", unit: " · M\(agent.mindscape)",
                         style: PublicType.figureMeta, unitStyle: PublicType.unitSmall)
        }
    }

    @ViewBuilder private var grade: some View {
        if let tier = agent.tier {
            Text(tier.rawValue).publicText(PublicType.gradeWhisper, color: tier == .zero ? AgentsStyle.gold : nil)
                .lineLimit(1).fixedSize().layoutPriority(1)
        }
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
            AgentsPortrait(name: coming.name, art: coming.art, attribute: coming.attribute,
                           framing: AgentArtFraming(coming.face, role: .tile))
                .aspectRatio(1, contentMode: .fit)
                .opacity(AgentsStyle.comingDim)
            AgentsTileName(name: coming.name, color: PublicColor.detail).padding(.top, 7)
            Text(opens).publicText(AgentsStyle.comingNote).publicLineLimit().frame(minHeight: 17, alignment: .leading)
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
            AgentsTileName(name: bangboo.name).padding(.top, 7)
            HStack(spacing: 0) {
                AgentsLevelDot()
                PublicFigure("\(bangboo.level)", unit: " · R\(bangboo.rank)", style: PublicType.figureMeta,
                             unitStyle: PublicType.unitSmall)
            }
            .frame(minHeight: 17, alignment: .leading)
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
