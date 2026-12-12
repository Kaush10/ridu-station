import Foundation
import StationCore
import StationDesignKit
import SwiftUI

/// The label row at the top of a workspace sheet.
struct AgentSheetKicker<Trailing: View>: View {
    let text: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            Text(text.uppercased())
                .fixedPublicFont(.text(10, .medium))
                .tracking(1.4)
                .foregroundStyle(PublicColor.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            trailing
        }
        .frame(height: 28)
        .padding(.horizontal, 4)
    }
}

extension AgentSheetKicker where Trailing == EmptyView {
    init(text: String) {
        self.init(text: text) { EmptyView() }
    }
}

struct AgentSavedReference: View {
    let date: Date
    var showsTime = true
    @Environment(PublicStation.self) private var station

    var body: some View {
        let timeZone = station.inputs.region.timeZone
        let day = date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted,
                                                  locale: Locale(identifier: "en_GB"), timeZone: timeZone)
            .weekday(.abbreviated).day().month(.abbreviated).year(.omitted))
        let time = CodexFormat.savedTime(date, timeZone: timeZone)
        Text(showsTime ? "Saved reference · \(day), \(time)" : "Saved reference · \(day)")
            .publicText(PublicTextStyle(10, color: PublicColor.muted))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }
}

struct AgentSheetLCDFigure: View {
    let text: String
    var amber = false
    var size: CGFloat = 14

    var body: some View {
        Text(text)
            .fixedPublicFont(.text(size, .bold))
            .monospacedDigit()
            .foregroundStyle(amber ? PublicColor.amber : PublicColor.lcdInk)
            .publicGlow(amber ? PublicColor.lcdAmberGlow : PublicColor.lcdGlow, radius: 3)
            .lineLimit(1)
    }
}

struct AgentSheetAvatar: View {
    let agent: AgentsBoard.Agent
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            PublicColor.bezel
            if let framing = AgentArtFraming(agent.face, role: .avatar), agent.art != nil {
                PublicFramedImage(agent.art, framing: framing.cacheName) { framing.place(image: $0, frame: $1) } placeholder: {
                    EmptyView()
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}

struct AgentSheetDot: View {
    var body: some View {
        Circle().fill(PublicColor.down).frame(width: 5, height: 5).padding(.top, 6)
    }
}

enum AgentSheetStyle {
    static let factionLabel = PublicTextStyle(10, .medium, tracking: 0.14, color: PublicColor.white.opacity(0.6))
    static let identity = PublicTextStyle(13, .semibold, color: PublicColor.white.opacity(0.85))
    static let sectionLabel = PublicTextStyle(10, tracking: 0.12, color: PublicColor.white.opacity(0.45))
    static let actionInk = Color(rgba: 0xE6EAF1FF)
    static let actionKey = PublicSurface(shape: .rounded(12), paints: [.vertical([(0x3A3D44FF, 0), (0x2C2E33FF, 1)])],
                                         shadows: [.inset(0, 1, 0, 0, 0xFFFFFF2E), .outer(0, 0, 0, 1, 0x000000FF),
                                                   .outer(0, 2, 3, 0, 0x00000080)])
    static let slab = PublicSurface.slab(shape: .continuous(24), contact: true)
    static func well(_ radius: CGFloat) -> PublicSurface {
        PublicSurface(shape: .continuous(radius), paints: [.solid(Color(rgba: 0x1A1B1EFF))],
                      shadows: [.inset(0, 0, 0, 1, 0xFFFFFF0F)], glassRole: .well)
    }
    static func card(_ radius: CGFloat) -> PublicSurface {
        PublicSurface(shape: .continuous(radius), paints: [.vertical([(0x2A2C30FF, 0), (0x17181BFF, 0.55), (0x0F1012FF, 1)])],
                      shadows: [.inset(0, 0, 0, 1, 0x000000CC), .inset(0, 1, 0, 0, 0xFFFFFF1A), .outer(0, 0, 0, 1, 0x000000FF),
                                .outer(0, 10, 24, -8, 0x000000B3)], glassRole: .tile)
    }
    static func lcd(_ radius: CGFloat) -> PublicSurface {
        PublicSurface(shape: .rounded(radius), paints: [.solid(PublicColor.lcdGlass)],
                      shadows: [.inset(0, 2, 3, 0, 0x000000E6), .inset(0, 0, 0, 1, 0xFFFFFF0D), .outer(0, 1, 0, 0, 0xFFFFFF12)],
                      glassRole: .well)
    }
    static let satin = satin(14)
    static func satin(_ radius: CGFloat) -> PublicSurface {
        PublicSurface.chrome(.satin, shape: .rounded(radius), lift: 2, keyline: false, glint: false)
    }
    static func slot(_ radius: CGFloat) -> PublicSurface {
        PublicSurface(shape: .continuous(radius), paints: [.vertical([(0x2B2D34FF, 0), (0x212329FF, 1)])],
                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF14), .outer(0, 0, 0, 1, 0x000000FF)])
    }
    static let slotDetail = PublicSurface(shape: .continuous(18), paints: [.solid(Color(rgba: 0x17181BFF))],
                                         shadows: [.inset(0, 1, 2, 0, 0x000000B3), .inset(0, 0, 0, 1, 0xFFFFFF0A),
                                                   .outer(0, 1, 0, 0, 0xFFFFFF0D)])
    static let slotBadge = PublicSurface(shape: .capsule, paints: [.solid(PublicColor.bezel)])

    static let hairline = Color(rgba: 0xFFFFFF0D)
    static let lcdHead = PublicColor.a1Green.opacity(0.56)

    static func tier(_ size: CGFloat) -> PublicTextStyle {
        PublicTextStyle(size, .heavy, expanded: true, tracking: -0.02, maxScale: 1.2)
    }
    static func delta(_ value: Double) -> Color { value >= 0 ? PublicColor.up : PublicColor.down }
}

extension AgentSheetStyle {
    static let frontSlab = PublicSurface.slab(shape: .continuous(28), contact: true)
}

struct AgentDrawerSliver: View {
    let height: CGFloat
    let radius: CGFloat
    let visible: Bool

    var body: some View {
        if visible {
            Color.clear
                .frame(width: 40, height: height)
                .publicSurface(AgentSheetStyle.card(radius))
                .accessibilityHidden(true)
        }
    }
}

struct AgentDrawerWell<Content: View>: View {
    @Environment(\.stationSheetSurface) private var surface
    let title: String
    var value: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title.uppercased())
                    .fixedPublicFont(.text(9, .medium, tabular: true))
                    .tracking(0.72)
                    .foregroundStyle(surface == .glass ? PublicColor.figureDim : PublicColor.muted)
                if let value {
                    Spacer(minLength: 1)
                    Text(value).publicRoll(value).publicText(PublicTextStyle(13, .heavy, tabular: true))
                }
            }
            content
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .publicSurface(AgentSheetStyle.lcd(16))
        .accessibilityElement(children: .combine)
    }
}

struct AgentDrawerStrip<Trailing: View>: View {
    let title: String
    let subtitle: String
    let portrait: URL?
    var framing: AgentArtFraming?
    let pager: String
    var showsSliver = false
    var rank: Rarity?
    var fitsPortrait = false
    @ViewBuilder let trailing: Trailing

    var body: some View {
        ZStack(alignment: .trailing) {
            AgentDrawerSliver(height: 68, radius: 14, visible: showsSliver)
            HStack(spacing: 12) {
                Group {
                    if fitsPortrait {
                        PublicRemoteImage(portrait, fit: true).crtGlass(radius: 11, depth: .strip)
                    } else {
                        AgentsPortrait(name: title, art: portrait, radius: 11, depth: .strip,
                                       focus: UnitPoint(x: 0.5, y: 0.16), monogram: 30, framing: framing)
                    }
                }
                .frame(width: 84, height: 74)
                .deckFace(title)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        if let rank {
                            Text(rank.rawValue).publicText(PublicTextStyle(11, .black, italic: true, color: PublicColor.onLit))
                                .frame(width: 18, height: 18)
                                .background(rank == .s ? PublicColor.rankS : PublicColor.rankA, in: .rect(cornerRadius: 4))
                        }
                        if fitsPortrait {
                            Text(title)
                                .publicText(PublicTextStyle(24, .black, expanded: true, tracking: -0.02, maxScale: 1.2))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        } else {
                            StationDisplayHeading(title, size: 28)
                        }
                    }
                    Text(subtitle)
                        .publicText(PublicTextStyle(12, .semibold, color: PublicColor.white.opacity(0.7)))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
                VStack(spacing: 0) {
                    trailing
                    Text(pager).publicRoll(pager).publicText(PublicTextStyle(10, .semibold, tabular: true, color: PublicColor.muted))
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.trailing, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PublicColor.artGround, in: .rect(cornerRadius: 11))
            .padding(5)
            .publicSurface(AgentSheetStyle.card(16))
            .padding(.trailing, showsSliver ? 12 : 0)
        }
        .frame(height: 84)
    }
}

struct AgentDrawerTab: View {
    let title: String
    let readout: String
    var accent: String?
    let selected: Bool
    var height: CGFloat = 70
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title.uppercased())
                    .fixedPublicFont(.text(11, .semibold))
                    .tracking(0.66)
                    .foregroundStyle(selected ? PublicColor.onLit.opacity(0.7) : PublicColor.muted)
                Text("\(readout)\(Text(accent ?? "").foregroundColor(selected ? PublicColor.onLit : PublicColor.amber))")
                    .fixedPublicFont(.text(13, .bold))
                    .monospacedDigit()
                    .foregroundStyle(selected ? PublicColor.onLit : PublicColor.lcdInk)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 10)
            .padding(.bottom, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height, alignment: .bottom)
            .publicSurface(selected ? AgentSheetStyle.satin : AgentSheetStyle.card(14))
            .contentShape(.rect)
        }
        .buttonStyle(DeckTabPressStyle(selected: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

nonisolated enum AgentDrawerFixture {
    static var board: String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "AgentDrawerBoard")
        #else
        nil
        #endif
    }

    static var fullBuild: Bool { board == "04.2" || board == "04.6" }
}
