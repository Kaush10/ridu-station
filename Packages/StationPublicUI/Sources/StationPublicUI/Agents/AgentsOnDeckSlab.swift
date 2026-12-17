import StationCore
import StationDesignKit
import SwiftUI

struct AgentsOnDeckAnchor: View {
    let faces: AgentsDeckFaces
    let list: AgentsList
    var lit = true
    var pace: Double = 1
    var menu: AgentsDeckMenu?
    @State private var pressing = false
    let onOpen: () -> Void
    let onSwap: () -> Void

    var body: some View {
        if let deck = faces[list] {
            let hasTab = faces.tab(under: list) != nil
            ZStack(alignment: .top) {
                if hasTab {
                    ZStack {
                        if let tab = faces.bangbooTab {
                            AgentsTuckedTab(tab: tab, visible: list == .agents, onSwap: onSwap)
                        }
                        AgentsTuckedTab(tab: faces.agentTab, visible: list == .bangboos, onSwap: onSwap)
                    }
                    .offset(y: AgentsOnDeckLayout.slabHeight - AgentsOnDeckLayout.tuck)
                }
                AgentsSlab {
                    ZStack {
                        PublicColor.crtInk
                        ForEach(faces.screens, id: \.isBangboo) { face in
                            let on = lit && face.isBangboo == deck.isBangboo
                            AgentsOnDeckScreen(deck: face, on: on)
                                .deckFace(face.subject)
                                .todayPower(on, enter: TodayDeckCues.crtOn, exit: TodayDeckCues.crtDown)
                        }
                    }
                    .frame(height: AgentsOnDeckLayout.screenHeight)
                } controls: {
                    ZStack {
                        ForEach(faces.screens, id: \.isBangboo) { face in
                            AgentsOnDeckStateRow(deck: face)
                                .deckFace(face.subject)
                                .todayStage(lit && face.isBangboo == deck.isBangboo, away: TodayDeckCues.bayAway,
                                            enter: TodayDeckCues.bayIn, exit: TodayDeckCues.bayOut)
                        }
                    }
                    .padding(.horizontal, 6)
                }
                .publicPressed(pressing, release: PublicMotion.passLatch)
                .onTapGesture(perform: onOpen)
                .onLongPressGesture(minimumDuration: .infinity, perform: {}, onPressingChanged: { pressing = $0 })
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onOpen() }
                .accessibilityLabel("On deck, \(deck.name)")
                .accessibilityValue(AgentsOnDeckWords.value(deck))
                .accessibilityHint(deck.isBangboo ? "Opens the Bangboo" : "Opens the build")
                .accessibilityIdentifier("agents.onDeck")
                .overlay(alignment: .topTrailing) {
                    menu
                        .padding(22)
                        .todayStage(lit, away: TodayDeckCues.crtTextAway, enter: TodayDeckCues.crtTextIn,
                                    exit: TodayDeckCues.crtTextOut)
                }
            }
            .modifier(AgentsDeckFit(height: AgentsOnDeckLayout.slabHeight + (hasTab ? AgentsOnDeckLayout.peek : 0)))
            .transaction { transaction in
                if pace != 1 { transaction.animation = transaction.animation?.speed(pace) }
            }
        }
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

struct AgentsSlab<Screen: View, Controls: View>: View {
    @ViewBuilder let screen: () -> Screen
    @ViewBuilder let controls: () -> Controls

    var body: some View {
        VStack(spacing: 10) {
            screen()
                .clipShape(.rect(cornerRadius: 10))
                .padding(6)
                .background { PublicMorphSurface(.tvBezel) }
            controls().frame(height: 46)
        }
        .padding(12)
        .frame(width: AgentsOnDeckLayout.width, height: AgentsOnDeckLayout.slabHeight)
        .background { PublicSlabBacking(cornerRadius: DeckSlab.radius) }
        .contentShape(.rect(cornerRadius: DeckSlab.radius))
    }
}

struct AgentsOnDeckScreen: View {
    let deck: AgentsOnDeck
    let on: Bool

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
        .overlay(alignment: .topLeading) {
            osd.todayStage(on, away: TodayDeckCues.crtTextAway, enter: TodayDeckCues.crtTextIn, exit: TodayDeckCues.crtTextOut)
        }
        .overlay(alignment: .bottomLeading) { chyron }
    }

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
                .todayStage(on, away: TodayDeckCues.crtTextAway, enter: TodayDeckCues.crtTextIn, exit: TodayDeckCues.crtTextOut)
            if deck.isBangboo {
                Text(deck.name)
                    .fixedPublicFont(.text(26, .black, expanded: true))
                    .tracking(26 * -0.02)
                    .foregroundStyle(PublicColor.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(height: 30)
                    .todayHeadingSink(on, enter: TodayDeckCues.headingIn, exit: TodayDeckCues.crtTextOut)
            } else {
                // Its natural line is taller than Paper's 38 pt line box; fixed, it keeps its size and overhangs.
                StationDisplayHeading(deck.name, size: 38, width: 75)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(height: 38)
                    .todayHeadingSink(on, enter: TodayDeckCues.headingIn, exit: TodayDeckCues.crtTextOut)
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
            .todayStage(on, away: TodayDeckCues.crtTextAway, enter: TodayDeckCues.crtTextIn, exit: TodayDeckCues.crtTextOut)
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
    private let reference: CGRect

    private static let onDeckReference = CGRect(x: 108, y: -6, width: 254, height: 350)

    init?(face: AgentArtFace, reference: CGRect? = nil) {
        guard face.w > 0, face.w <= 1, (0...1).contains(face.x), (0...1).contains(face.y) else { return nil }
        self.face = face
        self.reference = reference ?? Self.onDeckReference
    }

    func place(image: CGSize, frame: CGSize) -> CGRect? {
        guard image.width > 0, image.height > 0 else { return nil }
        let scale = 0.1 * reference.width / (face.w * image.width)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        let center = CGPoint(x: reference.minX + 0.565 * reference.width, y: reference.minY + 0.1 * reference.height)
        return CGRect(x: center.x - face.x * size.width, y: center.y - face.y * size.height,
                      width: size.width, height: size.height)
    }

    var cacheName: String {
        let key = "ondeck:\(face.x),\(face.y),\(face.w)"
        return reference == Self.onDeckReference ? key : "\(key):\(reference)"
    }
}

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
                rankCell(rank).frame(width: 120, alignment: .leading)
                hairline
                cell("LEVEL", deck.level).padding(.leading, 12).frame(width: 58, alignment: .leading)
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
            .minimumScaleFactor(0.65)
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
            DeckChromeLetters(text: grade.tier, size: 22)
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
            DeckChromeLetters(text: "R\(rank)", size: 30)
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
        let spare = growing > 0 ? (bounds.width - widths.reduce(0, +)) / CGFloat(growing) : 0
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths) {
            let grown = width + (subview[AgentsOnDeckGrows.self] ? spare : 0)
            subview.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: grown, height: bounds.height))
            x += grown
        }
    }
}

struct AgentsTuckedTab: View {
    let tab: AgentsDeckTab
    var visible = true
    let onSwap: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pull: CGFloat = 0
    @State private var armed = false
    @State private var swaps = 0
    @State private var readyAt = Date.distantPast

    private var motion: Animation {
        if reduceMotion { return PublicMotion.passReduced }
        return TodayMotion.pace(visible ? PublicMotion.passLatch.delay(TodayDeckLayout.latchDelay) : PublicMotion.tabSnap)
    }

    var body: some View {
        control
            .offset(y: reduceMotion ? 0 : (visible ? pull : -AgentsOnDeckLayout.peek))
            .opacity(reduceMotion && !visible ? 0 : 1)
            .animation(motion, value: visible)
            .onChange(of: visible) { _, shown in
                if shown { readyAt = Date.now.addingTimeInterval(reduceMotion ? 0.2 : TodayMotion.wait(0.55)) }
                pull = 0
                armed = false
            }
            .sensoryFeedback(PublicHaptics.batteryArm, trigger: armed) { _, reached in reached }
            .sensoryFeedback(PublicHaptics.passTuck, trigger: swaps)
    }

    private var control: some View {
        face
            .padding(.horizontal, 10)
            .frame(width: AgentsOnDeckLayout.tabWidth, height: AgentsOnDeckLayout.tabHeight, alignment: .top)
            .clipShape(.rect(bottomLeadingRadius: 16, bottomTrailingRadius: 16))
            .publicSurface(.batteryTabFrame)
            .overlay(alignment: .bottom) { TodayTabGrip() }
            .contentShape(TodayDeckTabBand())
            .onTapGesture(perform: commit)
            #if os(iOS)
            .gesture(TodayTabTug(changed: changed, ended: ended, cancelled: cancel))
            #else
            .gesture(DragGesture(minimumDistance: 6)
                .onChanged { changed($0.translation.height) }
                .onEnded { ended($0.translation.height) })
            #endif
            .allowsHitTesting(visible)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tab.title.capitalized)
            .accessibilityValue([tab.line.lowercased(), tab.featured?.capitalized].compactMap(\.self).joined(separator: ", "))
            .accessibilityHint(tab.linksAccount ? "Opens HoYoLAB sign-in" : "Swaps the deck")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { commit() }
            .accessibilityIdentifier("agents.onDeck.tab")
            .accessibilityHidden(!visible)
    }

    private func changed(_ distance: CGFloat) {
        guard visible, Date.now >= readyAt else { return }
        if !reduceMotion {
            withAnimation(PublicMotion.takeOver) {
                pull = TodayPassTug.offset(forPull: distance, battery: true)
            }
        }
        armed = TodayPassTug.isArmed(pull: distance)
    }

    private func ended(_ distance: CGFloat) {
        if TodayPassTug.isArmed(pull: distance) { commit() } else { cancel() }
    }

    private func cancel() {
        armed = false
        withAnimation(PublicMotion.tabSnap) { pull = 0 }
    }

    private func commit() {
        guard visible, Date.now >= readyAt else { return }
        cancel()
        if !tab.linksAccount { swaps += 1 }
        onSwap()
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
            if !tab.avatars.isEmpty || tab.title.contains("+") { Spacer(minLength: 0) }
            if let featured = tab.featured {
                VStack(alignment: .trailing, spacing: 3) {
                    TodayLCDText("NEXT", size: 11, weight: .semibold, tracking: 0.08,
                                 ink: PublicColor.a1Green.opacity(PublicInkLevel.label))
                        .frame(height: 13)
                    Text(featured)
                        .fixedPublicFont(.lcd(14, .semibold))
                        .tracking(14 * 0.02)
                        .foregroundStyle(PublicColor.a1Green)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .frame(height: 16)
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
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
