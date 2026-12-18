#if DEBUG
import StationCore
import StationDesignKit
import SwiftUI

/// The 01.5 icon sheet and the 01.6 A7 contact sheet, drawn from runtime art for side-by-side checks against the spec.
struct OfficialArtLab: View {
    enum Page: String, CaseIterable, Identifiable {
        case icons, framing, hero
        var id: Self { self }
    }

    @State var page: Page = .icons
    var onClose: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Page", selection: $page) {
                    Text("01.5 Icons").tag(Page.icons)
                    Text("01.6 A7").tag(Page.framing)
                    Text("Hero").tag(Page.hero)
                }
                .pickerStyle(.segmented)
                if let onClose { Button("Close", action: onClose) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            ScrollView {
                switch page {
                case .icons: OfficialIconSheet()
                case .framing: AgentFramingSheet()
                case .hero: AgentHeroSheet()
                }
            }
            .scrollIndicators(.hidden)
        }
        .background(PublicColor.ground)
    }
}

private enum LabStyle {
    static let section = PublicTextStyle(11, .semibold, tracking: 0.12, color: PublicColor.faint)
    static let name = PublicTextStyle(13, .semibold)
    static let token = PublicTextStyle(13)
    static let note = PublicTextStyle(10, color: PublicColor.faint)
    static let meta = PublicTextStyle(12, color: PublicColor.detail)
    static let attributes: [(Attribute, CatalogAgent.SubAttribute?, String)] = [
        (.physical, nil, "MAIN"), (.fire, nil, "MAIN"), (.ice, nil, "MAIN"), (.electric, nil, "MAIN"),
        (.ether, nil, "MAIN"), (.wind, nil, "MAIN"), (.lumiflux, nil, "MAIN · TINT APPROX."),
        (.ice, .init(rawValue: "Frost"), "SUB OF ICE"), (.ether, .init(rawValue: "Auric Ink"), "SUB OF ETHER"),
        (.physical, .init(rawValue: "Honed Edge"), "SUB OF PHYSICAL"),
        (.fire, .init(rawValue: "Genesis Flare"), "SUB OF FIRE"),
    ]
    static let specialties: [Specialty] = [.attack, .stun, .anomaly, .support, .defense, .rupture, .armorer]
    static let factions = ["Yunkui Summit", "Victoria Housekeeping Co.", "Spook Shack", "Cunning Hares",
                           "Belobog Heavy Industries", "Sons of Calydon"]
    static let discs = ["Yunkui Tales", "King of the Summit", "Branch & Blade Song", "Astral Voice", "Freedom Blues",
                        "Woodpecker Electro"]
    static let agents = ["Yixuan", "Lucia", "Lycaon", "\u{4a}ane", "Ju Fufu", "Ben"]
}

private struct ArtLabSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).publicText(LabStyle.section)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.bottom, 20)
    }
}

private struct SearchTokenSample: View {
    let icon: OfficialIcon
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            icon
            Text(title).publicText(LabStyle.token).lineLimit(1).fixedSize()
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .frame(height: 28)
        .background(PublicColor.bezel, in: .capsule)
    }
}

/// The corner a tile or W-Engine card gives its glyph: a diagonal cut stroked in the edge tint, the icon at 18 pt.
private struct CornerSample: View {
    let icon: OfficialIcon
    let edge: Color

    var body: some View {
        ZStack(alignment: .topTrailing) {
            UnevenRoundedRectangle(topLeadingRadius: PublicRadius.iconWell).fill(PublicColor.recess)
            Path { path in
                path.move(to: CGPoint(x: 22, y: 0))
                path.addLine(to: CGPoint(x: 56, y: 0))
                path.addLine(to: CGPoint(x: 56, y: 34))
                path.closeSubpath()
            }
            .fill(PublicColor.ground)
            Path { path in
                path.move(to: CGPoint(x: 22, y: 0))
                path.addLine(to: CGPoint(x: 56, y: 34))
            }
            .stroke(edge, lineWidth: 2)
            icon.padding(1)
        }
        .frame(width: 56, height: 34)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: PublicRadius.iconWell))
    }
}

private struct OfficialIconSheet: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ArtLabSection(title: "ATTRIBUTES · 11 · TOKEN · ROW 16 · HDR 14 · TILE 18 · EDGE") {
                ForEach(Array(LabStyle.attributes.enumerated()), id: \.offset) { _, row in
                    let (attribute, sub, note) = row
                    let name = sub?.rawValue ?? attribute.rawValue
                    let tint = Attribute.tint(attribute, sub: sub)
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).publicText(LabStyle.name).lineLimit(1)
                            Text(note).publicText(LabStyle.note).lineLimit(1)
                        }
                        .frame(width: 92, alignment: .leading)
                        SearchTokenSample(icon: OfficialIcon(attribute, sub: sub, size: 16), title: name)
                            .frame(width: 118, alignment: .leading)
                        OfficialIcon(attribute, sub: sub, size: 16)
                        OfficialIcon(attribute, sub: sub, size: 14)
                        CornerSample(icon: OfficialIcon(attribute, sub: sub, size: 18), edge: tint)
                        RoundedRectangle(cornerRadius: PublicRadius.indicator).fill(tint).frame(width: 10, height: 10)
                    }
                    .frame(height: 40)
                }
            }
            ArtLabSection(title: "SPECIALTIES · 7 · TOKEN · ROW 16 · HDR 14 · W-ENG 18") {
                ForEach(LabStyle.specialties, id: \.self) { specialty in
                    HStack(spacing: 8) {
                        Text(specialty.rawValue).publicText(LabStyle.name).frame(width: 92, alignment: .leading)
                        SearchTokenSample(icon: OfficialIcon(specialty, size: 16), title: specialty.rawValue)
                            .frame(width: 118, alignment: .leading)
                        OfficialIcon(specialty, size: 16)
                        OfficialIcon(specialty, size: 14)
                        CornerSample(icon: OfficialIcon(specialty, size: 18), edge: AgentsStyle.specialtyEdge)
                    }
                    .frame(height: 40)
                }
            }
            ArtLabSection(title: "FACTIONS · SAMPLE 6 OF 22 · ROW 16 · HDR 14 · TILE META 14") {
                ForEach(LabStyle.factions, id: \.self) { faction in
                    HStack(spacing: 8) {
                        Text(faction).publicText(LabStyle.name).lineLimit(1).frame(width: 150, alignment: .leading)
                        OfficialIcon(faction: faction, size: 16)
                        OfficialIcon(faction: faction, size: 14)
                        HStack(spacing: 5) {
                            OfficialIcon(faction: faction, size: 14)
                            Text(faction).publicText(LabStyle.meta).lineLimit(1)
                        }
                    }
                    .frame(height: 32)
                }
            }
            ArtLabSection(title: "DRIVE DISC SETS · SAMPLE 6 OF 32 · TILE 100 · ROW 40") {
                let sets = LabStyle.discs.compactMap { name in PublicCatalog.bundled.discSets.first { $0.name == name } }
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(118), spacing: 8), count: 3), alignment: .leading,
                          spacing: 14) {
                    ForEach(sets, id: \.id) { set in
                        VStack(alignment: .leading, spacing: 8) {
                            DiscFace(set: set, size: 100)
                                .frame(width: 118, height: 118)
                                .background(PublicColor.recess, in: .rect(cornerRadius: PublicRadius.well))
                            HStack(spacing: 6) {
                                DiscFace(set: set, size: 40)
                                    .frame(width: 44, height: 44)
                                    .background(PublicColor.recess, in: .rect(cornerRadius: PublicRadius.lcd))
                                Text(set.name).publicText(LabStyle.name).lineLimit(2).minimumScaleFactor(0.8)
                            }
                        }
                    }
                }
            }
        }
        .padding(.top, 8)
    }
}

private struct ArtWell: View {
    let agent: CatalogAgent
    let role: AgentArtFraming.Role
    let width: CGFloat
    let height: CGFloat
    let radius: CGFloat

    var body: some View {
        Group {
            if let framing = AgentArtFraming(agent.artFace, role: role) {
                PublicFramedImage(agent.portrait, framing: framing.cacheName, live: framing.isMorphing) {
                    framing.place(image: $0, frame: $1)
                } placeholder: {
                    Color.clear
                }
            } else {
                Text(AgentsPortrait.monogram(agent.name)).publicText(LabStyle.name)
            }
        }
        .frame(width: width, height: height)
        .background(PublicColor.recess)
        .clipShape(.rect(cornerRadius: radius))
    }
}

private struct AgentFramingSheet: View {
    var body: some View {
        let agents = LabStyle.agents.compactMap { name in PublicCatalog.bundled.agents.first { $0.name == name } }
        VStack(alignment: .leading, spacing: 0) {
            ArtLabSection(title: "TILE · 118 × 178 · (0.50, 0.25) · FACE 0.29") {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(118), spacing: 8), count: 3), alignment: .leading,
                          spacing: 12) {
                    ForEach(agents, id: \.id) { agent in
                        VStack(alignment: .leading, spacing: 4) {
                            ArtWell(agent: agent, role: .tile, width: 118, height: 178, radius: PublicRadius.tile)
                            Text(agent.name).publicText(LabStyle.name)
                        }
                    }
                }
            }
            ArtLabSection(title: "AVATAR · 64 · 44 · 28 · (0.50, 0.50) · FACE 0.46") {
                ForEach(agents, id: \.id) { agent in
                    HStack(alignment: .center, spacing: 12) {
                        ArtWell(agent: agent, role: .avatar, width: 64, height: 64, radius: PublicRadius.well)
                        ArtWell(agent: agent, role: .avatar, width: 44, height: 44, radius: PublicRadius.lcd)
                        ArtWell(agent: agent, role: .avatar, width: 28, height: 28, radius: PublicRadius.instrument)
                        Text(agent.name).publicText(LabStyle.name)
                    }
                }
            }
        }
        .padding(.top, 8)
    }
}

private struct AgentHeroSheet: View {
    var body: some View {
        let agents = LabStyle.agents.compactMap { name in PublicCatalog.bundled.agents.first { $0.name == name } }
        VStack(alignment: .leading, spacing: 0) {
            ArtLabSection(title: "HERO · 200 × 156 SHOWN AT 0.9 · (0.50, 0.34) · FACE 0.30") {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(180), spacing: 8), count: 2), alignment: .leading,
                          spacing: 12) {
                    ForEach(agents, id: \.id) { agent in
                        VStack(alignment: .leading, spacing: 4) {
                            ArtWell(agent: agent, role: .hero, width: 200, height: 156, radius: PublicRadius.drawerTile)
                                .scaleEffect(0.9, anchor: .topLeading)
                                .frame(width: 180, height: 140.4, alignment: .topLeading)
                            Text(agent.name).publicText(LabStyle.name)
                        }
                    }
                }
            }
            if let morphing = agents.first(where: { $0.name == "\u{4a}ane" }) {
                ArtLabSection(title: "MORPH · TILE → AVATAR · p 0 · 0.5 · 0.75 · 1") {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach([0, 0.5, 0.75, 1], id: \.self) { progress in
                            ArtWell(agent: morphing, role: .morph(progress), width: 118 + (44 - 118) * progress,
                                    height: 178 + (44 - 178) * progress, radius: PublicRadius.tile + (PublicRadius.lcd - PublicRadius.tile) * progress)
                        }
                    }
                }
            }
        }
        .padding(.top, 8)
    }
}

public extension View {
    /// Covers the app with the official art lab when launched with `-artLab icons|framing|hero|edit`.
    func officialArtLabLaunch(arguments: [String]) -> some View {
        overlay {
            if let index = arguments.firstIndex(of: "-artLab") {
                let name = arguments.indices.contains(index + 1) ? arguments[index + 1] : ""
                #if os(iOS)
                if name == "edit" { ArtworkLab() }
                else { OfficialArtLab(page: OfficialArtLab.Page(rawValue: name) ?? .icons) }
                #else
                OfficialArtLab(page: OfficialArtLab.Page(rawValue: name) ?? .icons)
                #endif
            }
        }
    }
}
#endif
