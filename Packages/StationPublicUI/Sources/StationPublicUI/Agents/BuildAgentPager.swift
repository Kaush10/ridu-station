import StationCore
import StationDesignKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct BuildAgentPager<Actions: View>: View {
    let board: BuildBoard
    let compact: Bool
    let onStep: (AgentID) -> Void
    @ViewBuilder let actions: Actions
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var center = 0
    @Environment(\.stationDrawerLandedLarge) private var full
    @Environment(\.stationSheetSurface) private var surface

    var body: some View {
        let canPage = board.step(1) != nil
        Group {
            if canPage {
                BuildAgentTrack(pages: pages, compact: compact, page: page)
                    .accessibilityElement(children: .combine)
                    .accessibilityAdjustableAction { page($0 == .increment ? 1 : -1) }
            } else {
                BuildAgentFace(agent: board.agent, faction: board.faction, compact: compact)
            }
        }
        .animation(PublicMotion.reducedToFade(PublicMotion.land, reduceMotion), value: center)
        .background(PublicColor.crtInk)
        .clipShape(.rect(cornerRadius: 12))
        .crtGlass(radius: 12, depth: compact ? .strip : .hero)
        .overlay(alignment: compact ? .trailing : .topTrailing) {
            HStack(alignment: compact ? .center : .top, spacing: 0) {
                if !compact, canPage {
                    DeckPageControls(subject: "agent", counter: board.position, canPage: { board.step($0) != nil }, page: page)
                }
                Spacer(minLength: 0)
                if compact {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) { actions }
                        if canPage {
                            let counter = board.position.replacingOccurrences(of: " ", with: "")
                            Text(counter).publicRoll(counter)
                                .fixedPublicFont(.lcd(10, .semibold))
                                .foregroundStyle(PublicColor.onAirPhosphor)
                        }
                    }
                } else {
                    VStack(spacing: 0) { actions }
                }
            }
            .padding(.horizontal, 4)
        }
        .padding(4)
        .background { PublicMorphSurface(PublicSurface.drawerTile(radius: 16).resolved(for: surface)) }
        .frame(height: compact ? 84 : full ? 216 : 244)
        .animation(PublicMotion.reducedToFade(PublicMotion.deckMorph, reduceMotion), value: compact)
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
    let compact: Bool
    let page: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: CGFloat = 0

    var body: some View {
        GeometryReader { box in
            let width = box.size.width
            ZStack {
                ForEach(pages) { slot in
                    BuildAgentFace(agent: slot.agent, faction: slot.faction, compact: compact)
                        .frame(width: width, height: box.size.height)
                        .offset(x: CGFloat(slot.offset) * width + drag)
                        .accessibilityHidden(slot.offset != 0)
                        .transition(reduceMotion ? .opacity : .identity)
                }
            }
            .contentShape(.rect)
            .buildSwipe { translation in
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

private struct BuildAgentFace: View {
    let agent: AgentsBoard.Agent
    let faction: String?
    let compact: Bool
    @Environment(\.stationSheetSurface) private var surface

    var body: some View {
        ZStack(alignment: .topLeading) {
            if compact {
                strip.transition(.opacity)
            } else {
                heroArt.overlay(alignment: .bottomLeading) { identity.padding(16) }
                    .transition(.opacity)
            }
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

    private var heading: some View {
        StationDisplayHeading(agent.name, size: compact ? 28 : 46)
    }

    private var strip: some View {
        HStack(spacing: 12) {
            Group {
                if let framing = AgentArtFraming(agent.face, role: .avatar), let art = agent.art {
                    PublicFramedImage(art, framing: framing.cacheName) { framing.place(image: $0, frame: $1) } placeholder: {
                        EmptyView()
                    }
                } else {
                    PublicRemoteImage(agent.art, focus: UnitPoint(x: 0.5, y: 0.16))
                }
            }
            .frame(width: 84)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                heading
                Text([agent.subAttribute?.rawValue ?? agent.attribute?.rawValue, agent.specialty?.rawValue,
                      "Lv \(agent.level) · M\(agent.mindscape)"].compactMap { $0 }.joined(separator: " · "))
                    .publicText(BuildStyle.body)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.trailing, 96)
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
            heading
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
            let reference = CGRect(x: geometry.size.width * 0.76 - 169.5, y: -10, width: 300, height: 414)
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

extension View {
    func buildSwipe(changed: @escaping (CGFloat) -> Void = { _ in },
                    end: @escaping (Int?) -> Void) -> some View {
        #if os(iOS)
        gesture(BuildSwipe(changed: changed, end: end))
        #else
        simultaneousGesture(DragGesture()
            .onChanged { if DeckSwipe.horizontal($0.translation) { changed($0.translation.width) } }
            .onEnded { end(DeckSwipe.step($0.translation, predicted: $0.predictedEndTranslation)) })
        #endif
    }
}

#if os(iOS)
private struct BuildSwipe: UIGestureRecognizerRepresentable {
    let changed: (CGFloat) -> Void
    let end: (Int?) -> Void

    func makeUIGestureRecognizer(context: Context) -> Pan {
        let pan = Pan()
        pan.maximumNumberOfTouches = 1
        pan.delegate = pan
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: Pan, context: Context) {
        let x = pan.translation(in: nil).x + pan.lead
        switch pan.state {
        case .began, .changed: changed(x)
        case .ended:
            let projected = x + pan.velocity(in: nil).x * 0.15
            end(DeckSwipe.step(CGSize(width: x, height: 0), predicted: CGSize(width: projected, height: 0)))
        case .cancelled, .failed: end(nil)
        default: break
        }
    }

    final class Pan: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
        var lead: CGFloat = 0

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            let travel = translation(in: nil)
            lead = travel.x
            let direction = travel == .zero ? velocity(in: nil) : travel
            return DeckSwipe.horizontal(CGSize(width: direction.x, height: direction.y))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other === (other.view as? UIScrollView)?.panGestureRecognizer
        }
    }
}
#endif
