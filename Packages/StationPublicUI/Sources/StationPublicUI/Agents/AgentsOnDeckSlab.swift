import StationCore
import StationDesignKit
import SwiftUI

/// 02.1 / 02.7 anchor: the On Deck slab with the other list's tab tucked 20 pt under it, 50 pt of the tab showing.
/// Laid out at 370 and scaled as one piece to the width it gets, like the Today deck.
struct AgentsOnDeckAnchor: View {
    let deck: AgentsOnDeck
    let tab: AgentsDeckTab?
    /// M8: false draws the CRT dark; the flip to true powers it on. The page owns the once-per-session flag.
    var lit = true
    /// Slows M8 in the lab.
    var pace: Double = 1
    let onOpen: () -> Void
    let onSwap: () -> Void

    var body: some View {
        VStack(spacing: -AgentsOnDeckLayout.tuck) {
            AgentsOnDeckSlab(deck: deck, lit: lit, pace: pace, onOpen: onOpen)
                .zIndex(1)
            if let tab {
                AgentsTuckedTab(tab: tab, onSwap: onSwap)
            }
        }
        .modifier(AgentsDeckFit(height: AgentsOnDeckLayout.slabHeight + (tab == nil ? 0 : AgentsOnDeckLayout.peek)))
    }
}

nonisolated enum AgentsOnDeckLayout {
    static let width: CGFloat = 370
    /// 12 + 6 + 184 + 6 + 10 + 46 + 12.
    static let slabHeight: CGFloat = 276
    static let screenHeight: CGFloat = 184
    /// The screen inside the slab's and bezel's padding: 370 − 2 × 12 − 2 × 6.
    static let screenWidth: CGFloat = 334
    static let tabWidth: CGFloat = 346
    static let tabHeight: CGFloat = 70
    static let tuck = TodayDeckTab.tuck
    static var peek: CGFloat { tabHeight - tuck }
    static let stripHeight: CGFloat = 64
    /// The slab and the strip both sit this far under the lip (02.1, 02.6).
    static let slabTop: CGFloat = 12
    /// The strip's pinned band at a 370 pt fit: 12 above it, the strip, 10 down to the pinned header (02.6).
    static let stripBand: CGFloat = slabTop + stripHeight + 10

    static func fit(_ available: CGFloat) -> CGFloat { available > 0 ? available / width : 1 }
}

/// Lays a 370-wide part out at its spec size and scales it to the width it is offered.
struct AgentsDeckFit: ViewModifier {
    let height: CGFloat
    @State private var fit: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .frame(width: AgentsOnDeckLayout.width, height: height, alignment: .top)
            .scaleEffect(fit, anchor: .top)
            .frame(maxWidth: .infinity)
            .frame(height: height * fit, alignment: .top)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { fit = AgentsOnDeckLayout.fit($0) }
    }
}

/// The ZZZ slab: TV bezel and CRT over a state row. A tap opens the subject (M1, wired by the page).
struct AgentsOnDeckSlab: View {
    let deck: AgentsOnDeck
    var lit = true
    var pace: Double = 1
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(spacing: 10) {
                AgentsOnDeckScreen(deck: deck)
                    .modifier(AgentsCRTPower(lit: lit, pace: pace))
                    .clipShape(.rect(cornerRadius: 10))
                    .padding(6)
                    .background { PublicMorphSurface(.tvBezel) }
                AgentsOnDeckStateRow(deck: deck)
                    .frame(height: 46)
                    .padding(.horizontal, 6)
            }
            .padding(12)
            .frame(width: AgentsOnDeckLayout.width, height: AgentsOnDeckLayout.slabHeight)
            .background { PublicSlabBacking(cornerRadius: 28) }
            .contentShape(.rect(cornerRadius: 28))
        }
        .buttonStyle(AgentsPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("On deck, \(deck.name)")
        .accessibilityValue(AgentsOnDeckWords.value(deck))
        .accessibilityHint(deck.isBangboo ? "Opens the Bangboo" : "Opens the build")
    }
}

/// M8: the CRT's brightness steps through `crtFlicker`, one value per `crtFlickerStep`, then opens fully on `crtOn`'s
/// curve by its 0.36 s. A black veil carries it, so nothing under it re-renders. Reduce Motion: lit at once.
struct AgentsCRTPower: ViewModifier {
    let lit: Bool
    var pace: Double = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let lit = lit, still = reduceMotion
        return content.overlay {
            PublicColor.black
                .keyframeAnimator(initialValue: 0.0, trigger: lit) { veil, darkness in
                    veil.opacity(lit ? (still ? 0 : darkness) : 1)
                } keyframes: { _ in
                    Self.darkness(pace: pace)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// The veil's darkness over time: `1 - crtFlicker`, one step per `crtFlickerStep`, then the `crtOn` ramp.
    @KeyframeTrackContentBuilder<Double>
    static func darkness(pace: Double) -> some KeyframeTrackContent<Double> {
        let step = PublicMotion.crtFlickerStep / pace
        let flicker = PublicMotion.crtFlicker.map { 1 - $0 }
        MoveKeyframe(flicker[0])
        LinearKeyframe(flicker[0], duration: step)
        MoveKeyframe(flicker[1])
        LinearKeyframe(flicker[1], duration: step)
        MoveKeyframe(flicker[2])
        LinearKeyframe(flicker[2], duration: step)
        MoveKeyframe(flicker[3])
        LinearKeyframe(flicker[3], duration: step)
        MoveKeyframe(flicker[4])
        LinearKeyframe(flicker[5], duration: PublicMotion.crtOnDuration / pace - 4 * step, timingCurve: PublicMotion.crtOnCurve)
    }
}

/// The CRT: art in a tinted glow, a left scrim for the chyron, the glass, then the on-screen text.
struct AgentsOnDeckScreen: View {
    let deck: AgentsOnDeck

    var body: some View {
        ZStack(alignment: .topLeading) {
            glow
            art
            LinearGradient(stops: [.init(color: PublicColor.crtInk.opacity(0.8), location: 0),
                                   .init(color: PublicColor.crtInk.opacity(0.6), location: 0.6),
                                   .init(color: PublicColor.crtInk.opacity(0), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: 200)
        }
        .frame(width: AgentsOnDeckLayout.screenWidth, height: AgentsOnDeckLayout.screenHeight, alignment: .topLeading)
        .clipped()
        .crtGlass(radius: 10, depth: .deck)
        .overlay(alignment: .top) {
            LinearGradient(colors: [PublicColor.crtInk.opacity(0.7), PublicColor.crtInk.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 48)
        }
        .overlay(alignment: .top) { osd }
        .overlay(alignment: .bottomLeading) { chyron }
    }

    /// A radial glow from the art's side, warmed by the subject's attribute.
    private var glow: some View {
        let center = deck.isBangboo ? UnitPoint(x: 0.70, y: 0.42) : UnitPoint(x: 0.72, y: 0.38)
        let size = CGSize(width: AgentsOnDeckLayout.screenWidth, height: AgentsOnDeckLayout.screenHeight)
        let reach = hypot(max(center.x, 1 - center.x) * size.width, max(center.y, 1 - center.y) * size.height)
        let base = PublicColor.crtGlow
        return RadialGradient(stops: [
            .init(color: base.mix(with: Attribute.tint(deck.attribute, sub: deck.subAttribute), by: 0.16), location: 0),
            .init(color: base, location: 0.58),
            .init(color: PublicColor.crtInk, location: 1),
        ], center: center, startRadius: 0, endRadius: reach)
    }

    @ViewBuilder private var art: some View {
        if let framing = deck.face.flatMap({ AgentsOnDeckArtFraming(face: $0) }), deck.art != nil {
            PublicFramedImage(deck.art, framing: framing.cacheName) { framing.place(image: $0, frame: $1) } placeholder: {
                EmptyView()
            }
        } else if deck.isBangboo {
            PublicRemoteImage(deck.art, fit: true)
                .frame(width: 200, height: 200)
                .offset(x: 142, y: -2)
        } else {
            PublicRemoteImage(deck.art, focus: .top)
                .frame(width: 254, height: 350)
                .offset(x: 108, y: -6)
        }
    }

    private var osd: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(PublicColor.up)
                .frame(width: 7, height: 7)
                .publicCastShadow(PublicColor.up.opacity(0.7), radius: 3, shape: .capsule)
            Text("ON DECK")
                .publicGlow(PublicColor.onAirGlow, radius: 3)
            Spacer(minLength: 8)
            Text(deck.position)
                .publicGlow(PublicColor.onAirGlow, radius: 3)
        }
        .fixedPublicFont(.lcd(12, .medium))
        .tracking(12 * 0.08)
        .foregroundStyle(PublicColor.onAirPhosphor)
        .lineLimit(1)
        .frame(height: 16)
        .padding(.top, 12)
        .padding(.horizontal, 14)
    }

    private var chyron: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(deck.kicker)
                .fixedPublicFont(.lcd(10, .medium))
                .tracking(10 * 0.14)
                .foregroundStyle(PublicColor.white.opacity(0.6))
                .lineLimit(1)
                .frame(height: 12)
            if deck.isBangboo {
                Text(deck.name)
                    .fixedPublicFont(.text(26, .black, expanded: true))
                    .tracking(26 * -0.02)
                    .foregroundStyle(PublicColor.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(height: 30)
            } else {
                // Its natural line is taller than Paper's 38 pt line box; fixed, it keeps its size and overhangs.
                StationDisplayHeading(deck.name, size: 38, width: 75)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(height: 38)
            }
            HStack(spacing: 6) {
                ForEach(Array(deck.tags.enumerated()), id: \.offset) { index, tag in
                    if index > 0 {
                        Text("·").fixedPublicFont(.text(12)).foregroundStyle(PublicColor.white.opacity(0.4))
                    }
                    if let icon = tag.icon {
                        OfficialIcon(url: icon, size: deck.isBangboo ? 14 : 15)
                    }
                    Text(tag.text)
                        .fixedPublicFont(.text(12, .semibold))
                        .foregroundStyle(PublicColor.white.opacity(0.8))
                        .lineLimit(1)
                }
            }
            .frame(height: 15)
        }
        .frame(width: 190, alignment: .leading)
        .padding(.leading, 16)
        .padding(.bottom, 14)
    }
}

/// The CRT's portrait, placed so every agent's face lands where 02.1 draws Yixuan's: Paper sets her portrait 254 pt
/// × 350 at (108, −6), which puts her face box (x 0.565, y 0.1, w 0.1) 25.4 pt wide, centred at (251.5, 29).
nonisolated struct AgentsOnDeckArtFraming: Hashable, Sendable {
    let face: AgentArtFace

    init?(face: AgentArtFace) {
        guard face.w > 0, face.w <= 1, (0...1).contains(face.x), (0...1).contains(face.y) else { return nil }
        self.face = face
    }

    static let faceWidth: CGFloat = 0.1 * 254
    static let faceCenter = CGPoint(x: 108 + 0.565 * 254, y: -6 + 0.1 * 350)

    func place(image: CGSize, frame: CGSize) -> CGRect? {
        guard image.width > 0, image.height > 0 else { return nil }
        let scale = Self.faceWidth / (face.w * image.width)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(x: Self.faceCenter.x - face.x * size.width, y: Self.faceCenter.y - face.y * size.height,
                      width: size.width, height: size.height)
    }

    var cacheName: String { "ondeck:\(face.x),\(face.y),\(face.w)" }
}

/// The slab's state row. Agent: grade | LEVEL | MIND | engine. Bangboo: rank | LEVEL | PARTNERS.
struct AgentsOnDeckStateRow: View {
    let deck: AgentsOnDeck

    var body: some View {
        AgentsOnDeckRowLayout {
            switch deck.cells {
            case .agent(let grade, let mind, let engine):
                gradeCell(grade).frame(width: 144, alignment: .leading)
                hairline
                cell("LEVEL", deck.level).padding(.leading, 12).layoutValue(key: AgentsOnDeckGrows.self, value: true)
                hairline
                cell("MIND", mind).padding(.leading, 12).layoutValue(key: AgentsOnDeckGrows.self, value: true)
                hairline
                engineCell(engine).padding(.leading, 10).layoutValue(key: AgentsOnDeckGrows.self, value: true)
            case .bangboo(let rank, let partners):
                rankCell(rank).frame(width: 128, alignment: .leading)
                hairline
                cell("LEVEL", deck.level).padding(.leading, 12).frame(width: 70, alignment: .leading)
                hairline
                partnersCell(partners).padding(.leading, 12).layoutValue(key: AgentsOnDeckGrows.self, value: true)
            }
        }
    }

    private var hairline: some View {
        PublicColor.white.opacity(0x14 / 255).frame(width: 1).padding(.vertical, 8)
    }

    private func label(_ text: String, ink: Color = PublicColor.muted) -> some View {
        Text(text)
            .fixedPublicFont(.lcd(10, .medium))
            .tracking(10 * 0.08)
            .foregroundStyle(ink)
            .lineLimit(1)
            .fixedSize()
            .frame(height: 12)
    }

    private func value(_ text: String) -> some View {
        Text(text)
            .fixedPublicFont(.text(17, .heavy, expanded: true, tabular: true))
            .foregroundStyle(PublicColor.text)
            .lineLimit(1)
            .fixedSize()
            .frame(height: 20)
    }

    private func cell(_ title: String, _ figure: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            label(title)
            value(figure)
        }
        .frame(maxHeight: .infinity, alignment: .leading)
    }

    private func gradeCell(_ grade: AgentsOnDeck.Grade) -> some View {
        HStack(spacing: 6) {
            AgentsChromeLetters(text: grade.tier, size: 22)
            if let lead = grade.lead {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lead)
                        .fixedPublicFont(.text(13, .semibold, tabular: true))
                        .foregroundStyle(grade.tone == .down ? PublicColor.down : PublicColor.up)
                        .lineLimit(1)
                        .frame(height: 15)
                    if let note = grade.note {
                        Text(note)
                            .fixedPublicFont(.lcd(10, .medium))
                            .tracking(10 * 0.02)
                            .foregroundStyle(PublicColor.muted)
                            .lineLimit(1)
                            .frame(height: 12)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func engineCell(_ engine: AgentsOnDeck.Engine) -> some View {
        HStack(spacing: 6) {
            OfficialIcon(url: engine.icon, size: 30)
                .opacity(engine.refinement == nil ? 0 : 1)
            VStack(alignment: .leading, spacing: 3) {
                label(engine.label, ink: engine.isSignature ? PublicColor.amber : PublicColor.muted)
                value(engine.value)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func rankCell(_ rank: Int) -> some View {
        HStack(spacing: 8) {
            AgentsChromeLetters(text: "R\(rank)", size: 30)
            VStack(alignment: .leading, spacing: 5) {
                label("RANK")
                HStack(spacing: 3) {
                    ForEach(1...5, id: \.self) { pip in
                        RoundedRectangle(cornerRadius: PublicRadius.pip)
                            .fill(PublicColor.figureDim.opacity(pip <= rank ? 1 : PublicInkLevel.ring))
                            .frame(width: 9, height: 6)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func partnersCell(_ partners: AgentsOnDeck.Partners) -> some View {
        HStack(spacing: 8) {
            if !partners.avatars.isEmpty {
                HStack(spacing: -8) {
                    ForEach(Array(partners.avatars.enumerated()), id: \.offset) { _, avatar in
                        AgentsOnDeckAvatar(avatar: avatar, size: 22, ring: PublicColor.tvBezelTop)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                label("PARTNERS")
                value(partners.line)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

/// A grade or rank in polished chrome: a flat face that steps to its shade 63% down, over its wall 2 pt below.
struct AgentsChromeLetters: View {
    let text: String
    let size: CGFloat

    var body: some View {
        let letters = Text(text)
            .fixedPublicFont(.text(size, .black, expanded: true))
            .tracking(size * -0.02)
            .lineLimit(1)
            .fixedSize()
            .frame(height: 34)
        letters
            .foregroundStyle(PublicColor.chromePolishedWall)
            .offset(y: 2)
            .overlay {
                letters.foregroundStyle(LinearGradient(stops: [.init(color: PublicColor.chromePolishedLit, location: 0),
                                                               .init(color: PublicColor.chromePolishedLit, location: 0.63),
                                                               .init(color: PublicColor.chromePolishedShade, location: 0.63),
                                                               .init(color: PublicColor.chromePolishedShade, location: 1)],
                                                       startPoint: .top, endPoint: .bottom))
            }
            .accessibilityHidden(true)
    }
}

/// A round portrait with a ring in the ground behind it: an agent framed by its face, a Bangboo drawn whole.
struct AgentsOnDeckAvatar: View {
    let avatar: AgentsOnDeck.Avatar
    let size: CGFloat
    let ring: Color

    var body: some View {
        ZStack {
            PublicColor.bezel
            if let framing = AgentArtFraming(avatar.face, role: .avatar), avatar.art != nil {
                PublicFramedImage(avatar.art, framing: framing.cacheName) { framing.place(image: $0, frame: $1) } placeholder: {
                    EmptyView()
                }
            } else {
                // A Bangboo's head: the whole portrait at 150%, held 20% from its top, as 02.1 crops it.
                PublicRemoteImage(avatar.art, fit: true)
                    .scaleEffect(1.5, anchor: UnitPoint(x: 0.5, y: 0.2))
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .background { Circle().fill(ring).padding(-2) }
        .accessibilityHidden(true)
    }
}

/// Marks a state-row cell that takes a share of the row's spare width, as CSS `flex-grow: 1` does.
nonisolated struct AgentsOnDeckGrows: LayoutValueKey {
    static let defaultValue = false
}

/// The state row as Paper lays it out: every cell at its own width, then the spare width shared evenly by the cells
/// that grow. An HStack would split it evenly first and squeeze the widest cell.
struct AgentsOnDeckRowLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return CGSize(width: proposal.width ?? sizes.reduce(0) { $0 + $1.width },
                      height: proposal.height ?? sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        let growing = subviews.filter { $0[AgentsOnDeckGrows.self] }.count
        let spare = growing > 0 ? max(0, bounds.width - widths.reduce(0, +)) / CGFloat(growing) : 0
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths) {
            let grown = width + (subview[AgentsOnDeckGrows.self] ? spare : 0)
            subview.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: grown, height: bounds.height))
            x += grown
        }
    }
}

/// The tab tucked under the slab. A tap swaps the deck to the other list (M3, wired by the page). Only the band below
/// the slab takes touches; the tuck is Today's 20 pt.
struct AgentsTuckedTab: View {
    let tab: AgentsDeckTab
    let onSwap: () -> Void

    var body: some View {
        Button(action: onSwap) {
            face
                .padding(.horizontal, 10)
                .frame(width: AgentsOnDeckLayout.tabWidth, height: AgentsOnDeckLayout.tabHeight, alignment: .top)
                .clipShape(.rect(bottomLeadingRadius: 16, bottomTrailingRadius: 16))
                .publicSurface(.batteryTabFrame)
                .overlay(alignment: .bottom) { TodayTabGrip() }
                .contentShape(TodayDeckTabBand())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.title.capitalized)
        .accessibilityValue([tab.line.lowercased(), tab.last.map { "last \($0.capitalized)" }]
            .compactMap(\.self).joined(separator: ", "))
        .accessibilityHint("Swaps the deck")
        .accessibilityAddTraits(.isButton)
    }

    private var face: some View {
        HStack(spacing: 8) {
            HStack(spacing: 10) {
                if !tab.avatars.isEmpty {
                    HStack(spacing: -6) {
                        ForEach(Array(tab.avatars.enumerated()), id: \.offset) { _, avatar in
                            AgentsOnDeckAvatar(avatar: avatar, size: 24, ring: PublicColor.tabFrameBottom)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    TodayLCDText(tab.title, size: 11, weight: .semibold, tracking: 0.08,
                                 ink: PublicColor.a1Green.opacity(PublicInkLevel.label))
                        .frame(height: 13)
                    TodayLCDText(tab.line, size: 14, weight: .semibold, tracking: 0.02, ink: PublicColor.a1Green)
                        .frame(height: 16)
                }
            }
            Spacer(minLength: 0)
            if let last = tab.last {
                VStack(alignment: .trailing, spacing: 3) {
                    TodayLCDText("LAST", size: 11, weight: .semibold, tracking: 0.08,
                                 ink: PublicColor.a1Green.opacity(PublicInkLevel.label))
                        .frame(height: 13)
                    TodayLCDText(last, size: 14, weight: .semibold, tracking: 0.02, ink: PublicColor.a1Green)
                        .frame(height: 16)
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
        .padding(.top, 22)
        .publicSurface(.batteryTabFace)
    }
}

enum AgentsOnDeckWords {
    static func value(_ deck: AgentsOnDeck) -> String {
        var parts = [deck.kicker.capitalized]
        switch deck.cells {
        case .agent(let grade, let mind, let engine):
            parts.append("grade \(grade.tier)")
            if let lead = grade.lead { parts.append([lead, grade.note?.lowercased()].compactMap(\.self).joined(separator: " ")) }
            parts += ["level \(deck.level)", mind, engine.isSignature ? "signature engine \(engine.value)" : "engine \(engine.value)"]
        case .bangboo(let rank, let partners):
            parts += ["rank \(rank)", "level \(deck.level)", "partners \(partners.line)"]
        }
        return parts.joined(separator: ", ")
    }
}
