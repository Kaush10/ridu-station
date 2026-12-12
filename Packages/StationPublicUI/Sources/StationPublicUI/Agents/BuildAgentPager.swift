import StationCore
import StationDesignKit
import SwiftUI

/// Keep the current page and its two neighbors alive. A page keeps its identity as it
/// crosses the viewport, including where the roster wraps or contains only two agents.
struct BuildAgentPager<Actions: View>: View {
    let board: BuildBoard
    let compact: Bool
    let full: Bool
    let onStep: (AgentID) -> Void
    @ViewBuilder let actions: Actions
    @Environment(PublicStation.self) private var station
    @Environment(\.stationSheetSurface) private var surface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState(resetTransaction: Transaction(animation: PublicMotion.land)) private var drag: CGFloat = 0
    @State private var cursor = 0

    var body: some View {
        let canPage = board.step(1) != nil
        GeometryReader { box in
            let stride = box.size.width + 10
            let radius = canPage && !reduceMotion ? 1 : 0
            ZStack {
                ForEach((cursor - radius)...(cursor + radius), id: \.self) { index in
                    let delta = index - cursor
                    if let agent = agent(at: delta) {
                        face(agent)
                            .frame(width: box.size.width, height: box.size.height)
                            .clipShape(.rect(cornerRadius: 16))
                            .offset(x: CGFloat(delta) * stride + drag)
                            .accessibilityHidden(delta != 0)
                    }
                }
            }
            .contentShape(.rect)
            .simultaneousGesture(DragGesture(minimumDistance: 10)
                .updating($drag) { value, distance, transaction in
                    guard canPage, !reduceMotion, DeckSwipe.horizontal(value.translation) else { return }
                    transaction.animation = nil
                    distance = min(stride, max(-stride, value.translation.width))
                }
                .onEnded { value in
                    guard let step = DeckSwipe.step(value.translation, predicted: value.predictedEndTranslation) else { return }
                    page(step)
                })
            .accessibilityAdjustableAction { page($0 == .increment ? 1 : -1) }
        }
        .frame(height: compact ? 72 : full ? 200 : 244)
        .clipped()
        .overlay(alignment: compact ? .trailing : .topTrailing) {
            HStack(alignment: compact ? .center : .top, spacing: 0) {
                if !compact, canPage {
                    DeckPageControls(subject: "agent", counter: board.position, canPage: { board.step($0) != nil }, page: page)
                }
                Spacer(minLength: 0)
                if compact { actions }
                else { VStack(spacing: 0) { actions } }
            }
            .padding(6)
        }
    }

    private func agent(at offset: Int) -> AgentsBoard.Agent? {
        guard offset != 0 else { return board.agent }
        return board.step(offset).flatMap(station.agentsBoard.agent)
    }

    private func page(_ step: Int) {
        guard let next = board.step(step) else { return }
        withAnimation(PublicMotion.reducedToFade(PublicMotion.land, reduceMotion)) {
            cursor += step
            onStep(next)
        }
    }

    @ViewBuilder private func face(_ agent: AgentsBoard.Agent) -> some View {
        if compact {
            HStack(spacing: 12) {
                AgentSheetAvatar(agent: agent, size: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text(agent.name).publicText(PublicTextStyle(22, .bold, tracking: -0.02, maxScale: 1.25))
                        .lineLimit(1).minimumScaleFactor(0.72)
                    Text("Lv \(agent.level)  ·  M\(agent.mindscape)  ·  \(agent.specialty?.rawValue ?? "–")")
                        .publicText(BuildStyle.body)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 6)
            .padding(.trailing, 94)
        } else {
            heroArt(agent)
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            if let rarity = agent.rarity {
                                PublicRankChip(rarity.rawValue, color: rarity == .s ? PublicColor.rankS : PublicColor.rankA)
                            }
                            if let faction = station.inputs.catalog.agent(agent.id)?.faction {
                                Text(faction.uppercased()).publicText(AgentSheetStyle.factionLabel)
                                    .frame(maxWidth: 166, alignment: .leading)
                                    .lineLimit(2)
                            }
                        }
                        Text(agent.name)
                            .publicText(PublicTextStyle(full ? 35 : 40, .black, expanded: true, tracking: -0.035, maxScale: 1.12))
                            .lineLimit(1).minimumScaleFactor(0.58)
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
                    .padding(16)
                }
        }
    }

    private func heroArt(_ agent: AgentsBoard.Agent) -> some View {
        let center = UnitPoint(x: 0.70, y: 0.36)
        return GeometryReader { geometry in
            let reference = CGRect(x: geometry.size.width * 0.69 - 169.5, y: 8, width: 300, height: 414)
            let reach = hypot(geometry.size.width * center.x, geometry.size.height * (1 - center.y))
            ZStack(alignment: .topLeading) {
                RadialGradient(stops: [.init(color: Color(rgba: 0x3A352AFF), location: 0),
                                       .init(color: Color(rgba: 0x151517FF), location: 0.58),
                                       .init(color: PublicColor.crtInk, location: 1)],
                               center: center, startRadius: 0, endRadius: reach)
                    .opacity(surface == .glass ? 0.68 : 1)
                if let face = agent.face, let framing = AgentsOnDeckArtFraming(face: face, reference: reference) {
                    PublicFramedImage(agent.art, framing: framing.cacheName) { framing.place(image: $0, frame: $1) } placeholder: {
                        EmptyView()
                    }
                } else {
                    PublicRemoteImage(agent.art, focus: .top)
                        .frame(width: reference.width, height: reference.height)
                        .offset(x: reference.minX, y: reference.minY)
                }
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
