import StationCore
import StationDesignKit
import SwiftUI

/// The daily pass claim, on the app's stage above everything. It ports the in-game Inter-Knot ticket, measured frame by
/// frame at 60 fps, and ends in the deck instead of fading away.
///
/// The ticket arrives one of two ways. Drawn: tapped from battery mode, it slides out from under the deck, then springs
/// up to the spotlight 40% down the screen, a little larger, while the app dims under a hatched scrim. From nowhere:
/// with pass mode already showing, it zooms down out of 122% and a blur onto the spotlight. While it waits it floats,
/// swaying a degree or so in depth, and a single glint catches its top corner.
///
/// Tapped, it opens on one continuous timeline (`TodayClaimOpen`): it winds up, shrinking 4.5% and turning 2° the
/// other way with a little shake, pops to 133% turning 2.6° anticlockwise and tipping back, wobbles there, and eases
/// back under a broad glare (a white band washing the whole ticket, a spectrum streak at its leading edge, a gold flare
/// over the character, rim light). As it lands it tears at the perforation, hinged at the left notch: the top kicks and
/// settles straight while the stub drops on a loose spring, past 6° and back, to hang torn at 4.5°; small twinkles glint on
/// the paper by the character. It never stops: it drifts a little smaller and around, then the slot catches it like a
/// magnet, a quick dip and an accelerating pull up into the deck's empty slot. The stub seals back on the way in, shut
/// before the ticket lands, and the deck takes the hit.
struct TodayClaimCeremony: View {
    let stage: TodayClaimStage
    let entry: TodayClaimStage.Entry
    let pass: TodayPass
    let art: CGImage?
    let frames: TodayClaimStage.Frames
    let reduceMotion: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    @State private var center: CGPoint
    @State private var scale: CGFloat
    @State private var opacity: Double
    @State private var printY: CGFloat
    @State private var foot: Double
    @State private var underSlab: Bool
    @State private var blur: CGFloat = 0
    @State private var tilt: Double = 0
    /// The float while the ticket waits: degrees of tip and sway in depth, and a breath of scale.
    @State private var nod: Double = 0
    @State private var sway: Double = 0
    @State private var breath: CGFloat = 1
    /// After the open lands: the slow linear drift smaller and around before the slot pulls it in, in degrees.
    @State private var lean: Double = 0
    /// The waiting ticket's one glint, 0 to 1.
    @State private var glint: Double = 0
    @State private var dim: Double = 0
    @State private var halves = false
    /// The torn stub's swing down about the left notch, in degrees.
    @State private var torn: Double = 0
    /// Counts opens: each one plays `TodayClaimOpen`'s timeline.
    @State private var opens = 0
    @State private var phase = Phase.arriving
    @State private var beat = Beat()
    @State private var screen = CGRect.zero

    private enum Phase { case arriving, focused, claiming }

    init(stage: TodayClaimStage, entry: TodayClaimStage.Entry, pass: TodayPass, art: CGImage?,
         frames: TodayClaimStage.Frames, reduceMotion: Bool) {
        self.stage = stage
        self.entry = entry
        self.pass = pass
        self.art = art
        self.frames = frames
        self.reduceMotion = reduceMotion
        // A drawn ticket's first frame is the stub it replaces, so the swap can't be seen.
        let drawn = entry == .drawn && !reduceMotion
        let plan = TodayClaimPlan(frames: frames, ticket: pass.ticket, screen: .zero)
        _center = State(initialValue: drawn ? plan.stubCenter : plan.slotCenter)
        _scale = State(initialValue: drawn ? plan.stubScale : plan.slotScale)
        _opacity = State(initialValue: drawn ? 1 : 0)
        _printY = State(initialValue: drawn ? plan.stubPrintY : TodayPassTicket.printY)
        _foot = State(initialValue: drawn ? 1 : 0)
        _underSlab = State(initialValue: drawn)
    }

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            ZStack(alignment: .topLeading) {
                TodayClaimScrim()
                    .opacity(dim)
                KeyframeAnimator(initialValue: TodayClaimPose(), trigger: opens) { pose in
                    ticket(plan, pose: pose)
                } keyframes: { _ in
                    TodayClaimOpen.keyframes
                }
                    .frame(width: proxy.size.width + origin.x, height: proxy.size.height + origin.y, alignment: .topLeading)
                    .clipShape(TodayOutsideSlab(slab: underSlab ? plan.slab : .null, radius: plan.slabRadius),
                               style: FillStyle(eoFill: true))
                    .offset(x: -origin.x, y: -origin.y)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: claim)
            .task {
                let frame = proxy.frame(in: .global)
                screen = frame
                await arrive(TodayClaimPlan(frames: frames, ticket: pass.ticket, screen: frame))
            }
        }
        .task(id: shouldFloat) { if shouldFloat { await hold() } }
        .ignoresSafeArea()
        // However the scene leaves the stage, the deck gets its ticket back.
        .onDisappear { stage.land() }
        .sensoryFeedback(trigger: beat) { _, beat in beat.feedback }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("today.passClaim")
        .accessibilityLabel("Inter-Knot Pass, claimed today")
        .accessibilityValue("\(pass.hero) Polychromes collected")
        .accessibilityHint("Puts the pass in the deck")
        .accessibilityAddTraits([.isButton, .isModal])
        .accessibilityAction { claim() }
    }

    private var plan: TodayClaimPlan { TodayClaimPlan(frames: frames, ticket: pass.ticket, screen: screen) }

    // MARK: Ticket

    /// The ticket in its state's place, posed by the open's timeline on top.
    private func ticket(_ plan: TodayClaimPlan, pose: TodayClaimPose) -> some View {
        face(plan, pose: pose)
            .frame(width: TodayPassTicket.fitWidth, height: TodayPassTicket.height)
            .overlay(alignment: .topLeading) {
                TodayClaimShine(progress: pose.shine, glow: pose.glow, card: plan.body)
                    .allowsHitTesting(false)
            }
            .rotation3DEffect(.degrees(tilt + nod + pose.tilt), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
            .rotation3DEffect(.degrees(sway + pose.sway), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .rotationEffect(.degrees(pose.spin + lean))
            .scaleEffect(scale * breath * pose.scale)
            // The zoom from nowhere carries motion blur only on its first 200 ms; at rest the radius is 0.
            .blur(radius: blur)
            .opacity(opacity)
            .position(center)
    }

    /// Torn, the two halves turn apart about the left notch: the top barely, the stub hanging down.
    @ViewBuilder private func face(_ plan: TodayClaimPlan, pose: TodayClaimPose) -> some View {
        let hinge = UnitPoint(x: 0, y: plan.tear / TodayPassTicket.height)
        if halves {
            ZStack(alignment: .topLeading) {
                paper(plan, pose: pose)
                    .clipShape(TodayTicketHalf(tear: plan.tear, upper: true))
                    .rotationEffect(.degrees(pose.top), anchor: hinge)
                paper(plan, pose: pose)
                    .clipShape(TodayTicketHalf(tear: plan.tear, upper: false))
                    .rotationEffect(.degrees(torn), anchor: hinge)
            }
        } else {
            paper(plan, pose: pose)
        }
    }

    /// The ticket, its glints drawn on the paper so they ride with it, and while it is still the stub it came from,
    /// the stub's paper foot and grip.
    private func paper(_ plan: TodayClaimPlan, pose: TodayClaimPose) -> some View {
        TodayPassTicket(pass: pass, art: art, printY: printY)
            .overlay(alignment: .topLeading) {
                TodayClaimSparks(progress: glint, card: plan.body, sparks: TodayClaimSparks.glint)
            }
            .overlay(alignment: .topLeading) {
                TodayClaimSparks(progress: pose.sparks, card: plan.body, sparks: TodayClaimSparks.twinkles)
            }
            .overlay(alignment: .topLeading) {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    TodayTabGrip()
                }
                .frame(width: TodayPassTicket.fitWidth, height: plan.footHeight)
                .background(PublicColor.ticketStubPaper)
                .clipShape(.rect(bottomLeadingRadius: plan.footRadius, bottomTrailingRadius: plan.footRadius))
                .offset(y: plan.body.maxY)
                .opacity(foot)
            }
    }

    // MARK: Arrival

    private func arrive(_ plan: TodayClaimPlan) async {
        if reduceMotion {
            still { center = plan.focusCenter; scale = plan.focusScale }
            withAnimation(PublicMotion.claimReduced) { opacity = 1; dim = 1 }
            phase = .focused
            return
        }
        switch entry {
        case .drawn: await draw(plan)
        case .fromNowhere: await zoomIn(plan)
        }
        guard !Task.isCancelled else { return }
        phase = .focused
    }

    private var shouldFloat: Bool { phase == .focused && scenePhase == .active && !reduceMotion && !systemReduceMotion }

    /// While it waits, the ticket drifts in depth one way and then the other, breathing 0.6%, and glints once.
    private func hold() async {
        var side = 1.0
        var glinted = glint != 0
        while phase == .focused {
            withAnimation(pace(PublicMotion.claimFloat)) {
                sway = 1.4 * side
                nod = -0.7 * side
                breath = side > 0 ? 1.006 : 1
            }
            if !glinted {
                glinted = true
                guard await pause(0.45), phase == .focused else { return }
                withAnimation(pace(PublicMotion.claimGlint)) { glint = 1 }
                guard await pause(1.95) else { return }
            } else {
                guard await pause(2.4) else { return }
            }
            side = -side
        }
    }

    /// Out from under the deck, then up to the spotlight.
    private func draw(_ plan: TodayClaimPlan) async {
        beat.play(.draw)
        withAnimation(pace(PublicMotion.claimDim)) { dim = 1 }
        withAnimation(pace(PublicMotion.claimDraw)) {
            center.y = plan.clearOfSlab(scale: scale)
            printY = TodayPassTicket.printY
            foot = 0
        }
        guard await pause(0.2) else { return }
        still { underSlab = false }
        withAnimation(pace(PublicMotion.claimLift)) { tilt = 10 }
        withAnimation(pace(PublicMotion.claimRise)) {
            center = plan.focusCenter
            scale = plan.focusScale
        }
        guard await pause(0.1) else { return }
        withAnimation(pace(PublicMotion.claimRise)) { tilt = 0 }
        guard await pause(0.3) else { return }
        beat.play(.focus)
    }

    /// Out of nowhere: from 122% and a blur straight onto the spotlight, as in game.
    private func zoomIn(_ plan: TodayClaimPlan) async {
        still {
            center = plan.focusCenter
            scale = plan.focusScale * 1.22
            blur = 10
            tilt = 14
        }
        withAnimation(pace(PublicMotion.claimDim)) { dim = 1 }
        guard await pause(0.1) else { return }
        withAnimation(pace(PublicMotion.claimAppear)) { opacity = 1 }
        withAnimation(pace(PublicMotion.claimZoom)) {
            scale = plan.focusScale
            blur = 0
            tilt = 0
        }
        guard await pause(0.18) else { return }
        beat.play(.focus)
    }

    // MARK: Claim

    private func claim() {
        guard phase == .focused else { return }
        phase = .claiming
        StationSound.play(.pass)
        let plan = plan
        Task { @MainActor in
            if reduceMotion { await settleReduced() } else { await open(plan) }
        }
    }

    private func open(_ plan: TodayClaimPlan) async {
        // The float stops where it is, and the timeline takes the ticket from rest.
        withAnimation(pace(PublicMotion.claimCalm)) {
            sway = 0
            nod = 0
            breath = 1
        }
        opens += 1
        guard await pause(TodayClaimOpen.pop) else { return }
        beat.play(.pop)
        guard await pause(TodayClaimOpen.tear - TodayClaimOpen.pop) else { return }
        still { halves = true }
        beat.play(.split)
        withAnimation(pace(PublicMotion.claimTear)) { torn = TodayClaimOpen.stubHang }
        guard await pause(TodayClaimOpen.drift - TodayClaimOpen.tear) else { return }

        // It never comes to rest: as the bounce lands it keeps shrinking and turning, slowly and evenly.
        withAnimation(pace(PublicMotion.claimDrift)) {
            breath = TodayClaimOpen.driftScale
            lean = TodayClaimOpen.driftLean
        }
        guard await pause(TodayClaimOpen.snap - TodayClaimOpen.drift) else { return }

        // Then the slot catches it like a magnet: a quick dip, and before the dip finishes the pull takes over and
        // accelerates it up into the slam. The two blend, so it reads as one swoosh. Still torn, the stub seals on the
        // way in, shut before it lands.
        // In depth it leans forward: the top tips toward you on the swoosh down, leans furthest in while the slot pulls
        // it up, and squares up just before the slam.
        withAnimation(pace(PublicMotion.claimDip)) {
            center.y += TodayClaimOpen.dip
            tilt = TodayClaimOpen.dipTilt
            sway = TodayClaimOpen.dipSway
        }
        guard await pause(TodayClaimOpen.pull) else { return }
        withAnimation(pace(PublicMotion.claimFly)) {
            center = plan.slotCenter
            scale = plan.slotScale
            breath = 1
            lean = 0
        }
        withAnimation(pace(PublicMotion.claimLean)) {
            tilt = TodayClaimOpen.pullTilt
            sway = TodayClaimOpen.pullSway
        }
        withAnimation(pace(PublicMotion.claimSeal)) { torn = 0 }
        withAnimation(pace(PublicMotion.claimUndim)) { dim = 0 }
        guard await pause(0.18) else { return }
        withAnimation(pace(PublicMotion.claimSquare)) {
            tilt = 0
            sway = 0
        }
        guard await pause(0.04) else { return }
        beat.play(.mag)
        still { halves = false }
        guard await pause(0.08) else { return }
        stage.land()
    }

    private func settleReduced() async {
        withAnimation(PublicMotion.claimReduced) {
            opacity = 0
            dim = 0
        }
        guard await pause(0.2) else { return }
        stage.land()
    }

    // MARK: Helpers

    private func pace(_ animation: Animation) -> Animation { TodayMotion.pace(animation) }

    /// Waits `seconds` of choreography time; false if the ceremony was torn down meanwhile.
    private func pause(_ seconds: Double) async -> Bool {
        (try? await TodayMotion.sleep(seconds)) != nil
    }

    private func still(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }
}

/// One haptic beat of the ceremony. Each play is a new value, so the same beat can land twice.
private struct Beat: Equatable {
    enum Kind { case none, draw, focus, pop, split, mag }

    private(set) var kind = Kind.none
    private var count = 0

    mutating func play(_ kind: Kind) {
        self.kind = kind
        count += 1
    }

    var feedback: SensoryFeedback? {
        switch kind {
        case .none: nil
        case .draw: PublicHaptics.claimDraw
        case .focus: PublicHaptics.claimFocus
        case .pop: PublicHaptics.claimPop
        case .split: PublicHaptics.claimSplit
        case .mag: PublicHaptics.claimMag
        }
    }
}

/// The open's pose over the ticket's resting place: a scale factor, turns in degrees (in the plane, tipped, swayed in
/// depth, and the torn top's kick about the left notch), and the glare, rim light and twinkles, 0 to 1. The stub's
/// hang outlasts the timeline, so the ceremony holds it in state.
struct TodayClaimPose {
    var scale: CGFloat = 1
    var spin: Double = 0
    var tilt: Double = 0
    var sway: Double = 0
    var top: Double = 0
    var shine: Double = 0
    var glow: Double = 0
    var sparks: Double = 0
}

/// The claim's open as one timeline, measured off the game at 60 fps. Times are seconds from the tap; every track
/// starts and ends at rest, so the ticket hands back to its state without a seam.
enum TodayClaimOpen {
    /// The pop lands and the ticket tears. As the bounce lands it drifts; then the slot pulls it in, the dip leading
    /// the pull by `pull` seconds. The timeline's last tracks (the twinkles) play on through the flight.
    static let pop = 0.068
    static let tear = 0.505
    static let drift = 0.6
    static let snap = 0.93
    static let pull = 0.07
    /// The drift's end: 1.5% smaller and turned 0.8°, and the dip's depth in points.
    static let driftScale: CGFloat = 0.985
    static let driftLean = -0.8
    static let dip: CGFloat = 12
    /// The parallax in degrees (negative tips the top toward you): leaning in on the dip, furthest in on the pull.
    static let dipTilt = -3.0
    static let dipSway = 0.6
    static let pullTilt = -5.0
    static let pullSway = 0.9
    /// Where the torn stub hangs, in degrees down about the left notch.
    static let stubHang = 4.5

    private static func t(_ seconds: Double) -> Double { TodayMotion.wait(seconds) }

    @KeyframesBuilder<TodayClaimPose> static var keyframes: some Keyframes<TodayClaimPose> {
        // Wind up: 4.5% smaller and turned the other way, then a pop to 133% that wobbles and eases back as the glare
        // crosses, landing on rest as it tears.
        KeyframeTrack(\.scale) {
            CubicKeyframe(0.955, duration: t(0.035))
            CubicKeyframe(0.972, duration: t(0.032))
            CubicKeyframe(1.31, duration: t(0.05))
            CubicKeyframe(1.33, duration: t(0.033))
            CubicKeyframe(1.32, duration: t(0.15))
            CubicKeyframe(1.29, duration: t(0.05))
            LinearKeyframe(1.15, duration: t(0.13))
            CubicKeyframe(1, duration: t(0.03))
            CubicKeyframe(1.012, duration: t(0.05))
            CubicKeyframe(1, duration: t(0.08))
            LinearKeyframe(1, duration: t(0.69))
        }
        // A 2° clockwise shake before the pop, 2.6° anticlockwise on it, a wobble, then square as it lands.
        KeyframeTrack(\.spin) {
            CubicKeyframe(1, duration: t(0.017))
            CubicKeyframe(2, duration: t(0.017))
            CubicKeyframe(0.4, duration: t(0.021))
            CubicKeyframe(0.9, duration: t(0.013))
            CubicKeyframe(-2.6, duration: t(0.049))
            CubicKeyframe(-1.3, duration: t(0.04))
            CubicKeyframe(-2.2, duration: t(0.04))
            CubicKeyframe(-1.6, duration: t(0.04))
            CubicKeyframe(-1.8, duration: t(0.06))
            CubicKeyframe(-1.5, duration: t(0.12))
            CubicKeyframe(-0.9, duration: t(0.066))
            CubicKeyframe(0, duration: t(0.027))
            LinearKeyframe(0, duration: t(0.82))
        }
        // It nods forward on the wind-up and tips back on the pop.
        KeyframeTrack(\.tilt) {
            CubicKeyframe(1.5, duration: t(0.035))
            CubicKeyframe(-5, duration: t(0.082))
            CubicKeyframe(-2, duration: t(0.183))
            CubicKeyframe(0, duration: t(0.2))
            LinearKeyframe(0, duration: t(0.83))
        }
        // Parallax: the pop swings its near edge toward you, and the ease back swings it past and home.
        KeyframeTrack(\.sway) {
            CubicKeyframe(-2.5, duration: t(0.117))
            CubicKeyframe(-1, duration: t(0.213))
            CubicKeyframe(1.2, duration: t(0.17))
            CubicKeyframe(0, duration: t(0.2))
            LinearKeyframe(0, duration: t(0.63))
        }
        // Torn, the top kicks 1.6° and settles straight.
        KeyframeTrack(\.top) {
            LinearKeyframe(0, duration: t(0.505))
            CubicKeyframe(-1.6, duration: t(0.045))
            CubicKeyframe(0.3, duration: t(0.06))
            CubicKeyframe(0, duration: t(0.06))
            LinearKeyframe(0, duration: t(0.66))
        }
        KeyframeTrack(\.shine) {
            LinearKeyframe(0, duration: t(0.27))
            CubicKeyframe(1, duration: t(0.23))
            LinearKeyframe(1, duration: t(0.83))
        }
        // The rim lights on the pop and goes out with the glare.
        KeyframeTrack(\.glow) {
            LinearKeyframe(0, duration: t(0.07))
            CubicKeyframe(1, duration: t(0.05))
            LinearKeyframe(1, duration: t(0.16))
            CubicKeyframe(0, duration: t(0.17))
            LinearKeyframe(0, duration: t(0.88))
        }
        KeyframeTrack(\.sparks) {
            LinearKeyframe(0, duration: t(0.58))
            LinearKeyframe(1, duration: t(0.75))
        }
    }
}

/// Where the ceremony's ticket stands, from the deck's frames and the screen, in global coordinates. Scales are of the
/// ticket's own 334 × 201 frame.
struct TodayClaimPlan {
    let slot: CGRect
    let stub: CGRect
    let slab: CGRect
    let screen: CGRect
    /// The ticket's body inside its frame, and the perforation across it.
    let body: CGRect
    let tear: CGFloat

    /// The perforation's notches span 169–199 px of the 296 px body: the tear runs through their centre.
    static let tearFraction: CGFloat = 184 / 296

    init(frames: TodayClaimStage.Frames, ticket: InterKnotTicketCatalog.Ticket, screen: CGRect) {
        slot = frames.slot
        stub = frames.stub
        slab = frames.slab
        self.screen = screen
        let width = TodayPassTicket.fitWidth
        let height = width * ticket.bodyRect.height / ticket.bodyRect.width
        body = CGRect(x: 0, y: TodayPassTicket.bodyInset, width: width, height: height)
        tear = body.minY + height * Self.tearFraction
    }

    /// The deck's own scale: its slot is the ticket's frame at rest.
    var slotScale: CGFloat { slot.width / TodayPassTicket.fitWidth }
    var slotCenter: CGPoint {
        CGPoint(x: slot.minX + slot.width / 2, y: slot.minY + TodayPassTicket.height * slotScale / 2)
    }

    /// A little larger than in the deck, never closer than 24 pt to the screen's sides, 40% down the screen.
    var focusScale: CGFloat {
        min(slotScale * 1.1, max(slotScale, (screen.width - 48) / TodayPassTicket.fitWidth))
    }
    var focusCenter: CGPoint { CGPoint(x: screen.midX, y: screen.minY + screen.height * 0.4) }

    /// The tab draws the ticket 346 wide with the body's foot on its art's clip line.
    private var tabScale: CGFloat { stub.width / TodayDeckTab.width }
    var stubScale: CGFloat { stub.width / TodayPassTicket.fitWidth }
    var stubCenter: CGPoint {
        let top = stub.minY + tabScale * TodayPassStubTab.clipHeight - stubScale * body.maxY
        return CGPoint(x: stub.midX, y: top + stubScale * TodayPassTicket.height / 2)
    }
    /// The tab's print, in the ticket's own coordinates.
    var stubPrintY: CGFloat {
        (tabScale * TodayPassStubTab.printY - (stubCenter.y - stubScale * TodayPassTicket.height / 2 - stub.minY))
            / stubScale
    }
    /// The stub's paper foot under the art, and its corners, in the ticket's coordinates.
    var footHeight: CGFloat { (TodayDeckTab.height - TodayPassStubTab.clipHeight) * TodayDeckTab.width / TodayPassTicket.fitWidth }
    var footRadius: CGFloat { 16 * TodayDeckTab.width / TodayPassTicket.fitWidth }

    var slabRadius: CGFloat { 28 * slab.width / TodayDeckLayout.width }

    /// The centre that puts the ticket's top 6 pt below the deck's foot.
    func clearOfSlab(scale: CGFloat) -> CGFloat {
        slab.maxY + 6 + scale * TodayPassTicket.height / 2
    }
}

/// The screen minus the deck's slab, so a ticket drawn out from under the deck shows only where it has come out.
nonisolated private struct TodayOutsideSlab: Shape {
    let slab: CGRect
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(rect.insetBy(dx: -2_000, dy: -2_000))
        if !slab.isNull { path.addRoundedRect(in: slab, cornerSize: CGSize(width: radius, height: radius), style: .continuous) }
        return path
    }
}

/// One side of the perforation, with room for the art that overhangs the ticket.
nonisolated private struct TodayTicketHalf: Shape {
    let tear: CGFloat
    let upper: Bool

    func path(in rect: CGRect) -> Path {
        let reach: CGFloat = 400
        return Path(upper
            ? CGRect(x: rect.minX - reach, y: rect.minY - reach, width: rect.width + 2 * reach, height: tear + reach)
            : CGRect(x: rect.minX - reach, y: rect.minY + tear, width: rect.width + 2 * reach, height: rect.height + reach))
    }
}

/// The dim behind the ticket: near-black with a faint diagonal hatch, as in game.
private struct TodayClaimScrim: View {
    var body: some View {
        PublicColor.claimScrim.opacity(0.8)
            .overlay {
                Canvas { context, size in
                    var hatch = Path()
                    let step: CGFloat = 7
                    var x = -size.height
                    while x < size.width {
                        hatch.move(to: CGPoint(x: x, y: size.height))
                        hatch.addLine(to: CGPoint(x: x + size.height, y: 0))
                        x += step
                    }
                    context.stroke(hatch, with: .color(PublicColor.white.opacity(0.035)), lineWidth: 1)
                }
            }
            .accessibilityHidden(true)
    }
}

/// The claim's light, as broad as the game's: a white glare band six tenths of the ticket wide crossing the body while
/// the whole ticket brightens under it, a spectrum streak on its leading edge across the label bar, a gold flare over
/// the character at the sweep's middle, and the rim lit while the ticket is popped.
private struct TodayClaimShine: View, Animatable {
    var progress: Double
    var glow: Double
    let card: CGRect

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(progress, glow) }
        set {
            progress = newValue.first
            glow = newValue.second
        }
    }

    private static let radius: CGFloat = 12

    var body: some View {
        let sweep = progress > 0 && progress < 1
        let flare = sin(.pi * progress)
        let band = card.width * 0.62
        let travel = card.width + band * 1.3
        let x = -travel / 2 + travel * progress
        ZStack {
            if sweep {
                PublicColor.white.opacity(0.2 * flare)
                LinearGradient(stops: [.init(color: PublicColor.white.opacity(0), location: 0),
                                       .init(color: PublicColor.white.opacity(0.4), location: 0.24),
                                       .init(color: PublicColor.white.opacity(0.95), location: 0.5),
                                       .init(color: PublicColor.white.opacity(0.4), location: 0.76),
                                       .init(color: PublicColor.white.opacity(0), location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: band, height: card.height * 1.8)
                    .rotationEffect(.degrees(18))
                    .offset(x: x)
                LinearGradient(colors: PublicColor.claimSpectrum, startPoint: .leading, endPoint: .trailing)
                    .frame(width: 120, height: card.height * 0.22)
                    .opacity(0.6)
                    .offset(x: x + band * 0.42, y: card.height * 0.36)
                RadialGradient(colors: [PublicColor.claimFlare.opacity(0.55), PublicColor.claimFlare.opacity(0)],
                               center: UnitPoint(x: 0.72, y: 0.36), startRadius: 0, endRadius: card.width * 0.4)
                    .opacity(flare)
            }
        }
        .frame(width: card.width, height: card.height)
        .clipShape(.rect(cornerRadius: Self.radius))
        .overlay {
            if glow > 0 {
                RoundedRectangle(cornerRadius: Self.radius)
                    .strokeBorder(PublicColor.white.opacity(0.7 * glow), lineWidth: 1.5)
                RoundedRectangle(cornerRadius: Self.radius)
                    .strokeBorder(PublicColor.white.opacity(0.18 * glow), lineWidth: 5)
            }
        }
        .blendMode(.plusLighter)
        .offset(y: card.minY)
        .accessibilityHidden(true)
    }
}

/// Small four-point twinkles on the paper, each blooming and fading in its own window of `progress` with a soft white
/// halo, as the game's glints: one at the waiting ticket's top corner, then a few by the character's edge once torn.
private struct TodayClaimSparks: View, Animatable {
    struct Spark {
        /// Where it sits, as fractions of the ticket's body; its size in points; and when it blooms, 0 to 1.
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
        let delay: Double
    }

    var progress: Double
    let card: CGRect
    let sparks: [Spark]

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    static let glint = [Spark(x: 0.985, y: 0.01, size: 8, delay: 0)]
    static let twinkles = [
        Spark(x: 0.93, y: 0.3, size: 7, delay: 0),
        Spark(x: 0.985, y: 0.52, size: 5, delay: 0.28),
        Spark(x: 0.84, y: 0.1, size: 6, delay: 0.5),
    ]
    /// Each twinkle lives for this share of `progress`, or the rest of it when it starts later.
    private static let window = 0.45

    var body: some View {
        ZStack(alignment: .topLeading) {
            if progress > 0 && progress < 1 {
                ForEach(sparks.indices, id: \.self) { index in
                    let spark = sparks[index]
                    let span = min(Self.window, 1 - spark.delay)
                    let local = sparks.count == 1 ? progress : min(max((progress - spark.delay) / span, 0), 1)
                    let bloom = sin(.pi * local)
                    ZStack {
                        TodayClaimSpark()
                            .fill(PublicColor.white.opacity(0.35))
                            .frame(width: spark.size * 1.8, height: spark.size * 1.8)
                        TodayClaimSpark()
                            .fill(PublicColor.white)
                            .frame(width: spark.size, height: spark.size)
                    }
                    .scaleEffect(bloom)
                    .rotationEffect(.degrees(30 * local))
                    .opacity(bloom)
                    .position(x: card.minX + card.width * spark.x, y: card.minY + card.height * spark.y)
                }
            }
        }
        .frame(width: card.maxX, height: card.maxY, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A four-point star with pinched waists.
nonisolated private struct TodayClaimSpark: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        let waist = r * 0.16
        return Path { path in
            path.move(to: CGPoint(x: c.x, y: c.y - r))
            path.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + waist, y: c.y - waist))
            path.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x + waist, y: c.y + waist))
            path.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - waist, y: c.y + waist))
            path.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x - waist, y: c.y - waist))
            path.closeSubpath()
        }
    }
}
