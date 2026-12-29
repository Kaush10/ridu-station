import StationCore
import StationDesignKit
import SwiftUI

struct BuildAgentPager<Actions: View>: View {
    let board: BuildBoard
    let height: CGFloat
    let onStep: (AgentID) -> Void
    @ViewBuilder let actions: Actions
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var center = 0
    @Environment(\.stationDrawerLandedLarge) private var full
    @Environment(\.stationSheetSurface) private var surface

    var body: some View {
        let canPage = !full && board.step(1) != nil
        Group {
            if canPage {
                BuildAgentTrack(pages: pages, height: height, page: page)
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(board.position)
                    .accessibilityAdjustableAction { page($0 == .increment ? 1 : -1) }
            } else {
                BuildAgentFace(agent: board.agent, faction: board.faction, height: height)
            }
        }
        .animation(nil, value: full)
        .animation(PublicMotion.reducedToFade(PublicMotion.land, reduceMotion), value: center)
        .background(PublicColor.crtInk)
        .clipShape(.rect(cornerRadius: 12))
        .crtGlass(radius: 12, depth: .hero, cached: false)
        .overlay(alignment: .topTrailing) {
            VStack(spacing: 0) { actions }.padding(.trailing, 4)
        }
        .padding(4)
        .background { PublicMorphSurface(PublicSurface.drawerTile(radius: 16).resolved(for: surface)) }
        .frame(height: height)
    }

    private var pages: [BuildAgentPage] {
        let current = BuildAgentPage(id: center, offset: 0, agent: board.agent, faction: board.faction)
        guard !reduceMotion else { return [current] }
        let roster = station.agentsBoard
        return (-1...1).compactMap { offset in
            if offset == 0 { return current }
            guard let id = board.step(offset), let agent = roster.agent(id) else { return nil }
            return BuildAgentPage(id: center + offset, offset: offset, agent: agent,
                                  faction: station.inputs.catalog.agent(id)?.faction)
        }
    }

    private func page(_ step: Int) {
        guard let next = board.step(step) else { return }
        center += step
        onStep(next)
    }
}

private struct BuildAgentPage: Identifiable {
    let id: Int
    let offset: Int
    let agent: AgentsBoard.Agent
    let faction: String?
}

private struct BuildAgentTrack: View {
    let pages: [BuildAgentPage]
    let height: CGFloat
    let page: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: CGFloat = 0

    var body: some View {
        GeometryReader { box in
            let width = box.size.width
            ZStack {
                ForEach(pages) { slot in
                    BuildAgentFace(agent: slot.agent, faction: slot.faction, height: height).equatable()
                        .frame(width: width, height: box.size.height)
                        .offset(x: CGFloat(slot.offset) * width + drag)
                        .accessibilityHidden(slot.offset != 0)
                        .transition(reduceMotion ? .opacity : .identity)
                }
            }
            .contentShape(.rect)
            .deckSwipe { translation in
                if !reduceMotion { drag = min(width, max(-width, translation)) }
            } end: { step in
                withAnimation(PublicMotion.reducedToFade(PublicMotion.land, reduceMotion)) {
                    drag = 0
                    if let step { page(step) }
                }
            }
        }
    }
}

struct BuildAgentFace: View, @MainActor Equatable {
    let agent: AgentsBoard.Agent
    let faction: String?
    let height: CGFloat
    @Environment(\.stationSheetSurface) private var surface

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.agent.id == rhs.agent.id
            && lhs.agent.name == rhs.agent.name
            && lhs.agent.art == rhs.agent.art
            && lhs.agent.face == rhs.agent.face
            && lhs.agent.rarity == rhs.agent.rarity
            && lhs.agent.attribute == rhs.agent.attribute
            && lhs.agent.subAttribute == rhs.agent.subAttribute
            && lhs.agent.specialty == rhs.agent.specialty
            && lhs.faction == rhs.faction
            && lhs.height == rhs.height
    }

    private var compression: CGFloat { min(1, max(0, (216 - height) / 104)) }

    var body: some View {
        heroArt
            .overlay(alignment: .bottomLeading) {
                identity
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.trailing, 72)
                    .padding(.leading, 16)
                    .padding(.bottom, 16 - 4 * compression)
            }
            .overlay {
                LinearGradient(stops: [.init(color: PublicColor.crtInk, location: 0),
                                       .init(color: .clear, location: 0.05),
                                       .init(color: .clear, location: 0.95),
                                       .init(color: PublicColor.crtInk, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                    .allowsHitTesting(false)
            }
            .accessibilityElement(children: .combine)
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let rarity = agent.rarity {
                    PublicRankChip(rarity.rawValue, color: rarity == .s ? PublicColor.rankS : PublicColor.rankA)
                }
                if let faction {
                    Text(faction.uppercased()).publicText(AgentSheetStyle.factionLabel)
                        .frame(maxWidth: 166, alignment: .leading)
                        .lineLimit(2)
                }
            }
            .opacity(max(0, 1 - compression * 1.5))
            .accessibilityHidden(compression > 0.65)
            StationDisplayHeading(agent.name, size: 46)
                .fixedSize(horizontal: false, vertical: true)
                .scaleEffect(1 - compression * 0.30, anchor: .bottomLeading)
                .frame(height: 54 - compression * 18, alignment: .bottomLeading)
            HStack(spacing: 5) {
                if let attribute = agent.subAttribute?.rawValue ?? agent.attribute?.rawValue {
                    OfficialIcon(agent.attribute, sub: agent.subAttribute, size: 15)
                    Text(attribute)
                }
                if let specialty = agent.specialty {
                    Text("·")
                    OfficialIcon(specialty, size: 15)
                    Text(specialty.rawValue)
                }
            }
            .publicText(AgentSheetStyle.identity)
            .lineLimit(1)
        }
    }

    private var heroArt: some View {
        let center = UnitPoint(x: 0.70, y: 0.36)
        return GeometryReader { geometry in
            let framing = DrawerArtFraming.agent(agent.face)
            let reach = hypot(geometry.size.width * center.x, geometry.size.height * (1 - center.y))
            ZStack(alignment: .topLeading) {
                RadialGradient(stops: [.init(color: Color(rgba: 0x3A352AFF), location: 0),
                                       .init(color: Color(rgba: 0x151517FF), location: 0.58),
                                       .init(color: PublicColor.crtInk, location: 1)],
                               center: center, startRadius: 0, endRadius: reach)
                    .opacity(surface == .glass ? 0.68 : 1)
                // Keep one decoded crop as the bezel moves. Only the visible portion of the portrait changes.
                let artHeight = max(208, height - 8)
                FramedArtwork(url: agent.art, slot: ArtworkSlot(.agent, .drawer, String(agent.id.rawValue)),
                              framing: framing.cacheName, knownSize: CGSize(width: geometry.size.width, height: artHeight),
                              place: framing.place) { EmptyView() }
                    .frame(height: artHeight)
                    .offset(y: -compression * 27)
                LinearGradient(colors: [PublicColor.crtInk.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 52)
                LinearGradient(stops: [.init(color: PublicColor.crtInk.opacity(0.85), location: 0),
                                       .init(color: PublicColor.crtInk.opacity(0.65), location: 0.60),
                                       .init(color: PublicColor.crtInk.opacity(0), location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: geometry.size.width * 0.65)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .clipped()
        }
        .accessibilityHidden(true)
    }
}
