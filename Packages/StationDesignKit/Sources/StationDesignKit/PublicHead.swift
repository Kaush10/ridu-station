import SwiftUI

nonisolated public struct PublicHeadBatteryStatus: Equatable, Sendable {
    public let reading: BatteryChamberReading?
    public let quantity: String?
    public let detail: String
    public let lip: LipTone

    public init(reading: BatteryChamberReading?, quantity: String?, detail: String, lip: LipTone) {
        self.reading = reading
        self.quantity = quantity
        self.detail = detail
        self.lip = lip
    }

    var accessibilityValue: String {
        [quantity ?? reading?.accessibilityValue, detail.lowercased()].compactMap { $0 }.joined(separator: ", ")
    }
}

private struct PublicHeadReadoutPreference: PreferenceKey {
    static let defaultValue: PublicHeadReadout? = nil

    static func reduce(value: inout PublicHeadReadout?, nextValue: () -> PublicHeadReadout?) {
        value = nextValue() ?? value
    }
}

public extension View {
    func publicHeadBatteryStatus(_ status: PublicHeadBatteryStatus) -> some View {
        preference(key: PublicHeadReadoutPreference.self, value: .battery(status))
    }

    func publicHeadReadout(_ readout: PublicHeadReadout?) -> some View {
        preference(key: PublicHeadReadoutPreference.self, value: readout)
    }
}

@Observable final class PublicHeadModel {
    var detent = HeadDetent.compact { didSet { turnDrum() } }
    var depth = PublicHeadGeometry.lipRow
    var held: CGFloat? { didSet { turnDrum() } }
    var pulling = false { didSet { turnDrum() } }
    /// The page holds still from the start of a pull on its top until its scroll comes to rest.
    var pinned = false
    @ObservationIgnored var page = PublicHeadOffset(y: 0, top: 0, height: 0)
    var armed = false { didSet { turnDrum() } }
    var landed = 0
    var crossed = 0
    var flashes = 0
    var scrolled: CGFloat = 0
    /// Stored, not derived from `held`, so the bar redraws when the drum turns instead of on every frame of a drag.
    private(set) var showsTitle = false
    @ObservationIgnored var flights: [PublicHeadFlight] = []
    @ObservationIgnored var landingTask: Task<Void, Never>?

    var mediumHeight: CGFloat = 0
    var expandedHeight: CGFloat = 0
    var top: CGFloat = 0
    var pageMinY: CGFloat = 0
    var stripBottom: CGFloat = 0
    var screen = CGSize.zero

    var geometry: PublicHeadGeometry {
        PublicHeadGeometry(mediumHeight: mediumHeight, expandedHeight: expandedHeight, top: top - barInset, screen: screen.height)
    }

    var barInset: CGFloat {
        guard stripBottom > 0 else { return 0 }
        return min(max(0, pageMinY - stripBottom), PublicHeadGeometry.lipRow)
    }

    var shown: CGFloat { held ?? depth }

    /// Where the drawer is drawn: settles in flight add up, as interpolating springs do.
    func presented(at now: ContinuousClock.Instant) -> CGFloat {
        held ?? flights.reduce(depth) { $0 + $1.depth(at: now) - $1.to }
    }

    private func turnDrum() {
        let title = pulling ? armed : held.map { geometry.progress($0) >= 0.5 } ?? (detent != .compact)
        if title != showsTitle { showsTitle = title }
    }
}

/// The host keeps the bar's other items in native `ToolbarItem`s (the sidebar button, the page's action); the head
/// takes the bar's centre. `trailingItems` is how many 44 pt items sit trailing, so the readout fills the bar between
/// them.
public struct PublicHead<Title: View, Medium: View, Expanded: View, Content: View>: View {
    @Binding private var detent: HeadDetent
    private let lip: LipTone
    private let readout: String
    private let pips: PublicReadoutPips?
    private let title: String
    private let titleFace: Title
    private let trailingItems: Int
    private let medium: Medium
    private let expanded: Expanded
    private let content: Content
    @State private var model = PublicHeadModel()
    @State private var dragStart: CGFloat?
    @State private var readoutStatus: PublicHeadReadout?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(detent: Binding<HeadDetent>, lip: LipTone, readout: String, pips: PublicReadoutPips? = nil,
                title: String, trailingItems: Int = 1, @ViewBuilder titleFace: () -> Title, @ViewBuilder medium: () -> Medium,
                @ViewBuilder expanded: () -> Expanded, @ViewBuilder content: () -> Content) {
        self._detent = detent
        self.lip = lip
        self.readout = readout
        self.pips = pips
        self.title = title
        self.titleFace = titleFace()
        self.trailingItems = trailingItems
        self.medium = medium()
        self.expanded = expanded()
        self.content = content()
    }

    private var hasExpanded: Bool { Expanded.self != EmptyView.self }
    private var activeLip: LipTone { readoutStatus?.lip ?? lip }

    private var drumWidth: CGFloat {
        let key = PublicMetric.tap + 12
        return max(0, model.screen.width - PublicMetric.gutter * 2 - key * 2 * CGFloat(max(1, trailingItems)))
    }

    public var body: some View {
        page
            .overlay {
                PublicHeadScrim(model: model)
                    .gesture(drag)
                    .onTapGesture { move(to: .compact, velocity: 0, touched: true) }
            }
            .overlay(alignment: .top) { drawer.offset(y: -model.barInset) }
            .onPreferenceChange(PublicHeadReadoutPreference.self) { readoutStatus = $0 }
            .onDisappear { model.landingTask?.cancel() }
            .onGeometryChange(for: PublicHeadFrame.self) { proxy in
                PublicHeadFrame(top: proxy.safeAreaInsets.top, minY: proxy.frame(in: .global).minY,
                                screen: CGSize(width: proxy.size.width,
                                               height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom))
            } action: { frame in
                model.top = frame.top
                model.pageMinY = frame.minY
                model.screen = frame.screen
            }
            .onChange(of: model.geometry, initial: true) { _, geometry in
                guard model.held == nil else { return }
                let depth = geometry.depth(model.detent)
                if model.depth != depth { model.depth = depth }
            }
            .onChange(of: detent, initial: true) { old, new in
                guard new != model.detent else { return }
                if old == new {
                    model.detent = new
                    model.depth = model.geometry.depth(new)
                } else {
                    move(to: new, velocity: 0, touched: false)
                }
            }
            .task { await HeadProbe.autoplay { move(to: $0, velocity: 0, touched: false) } } // PROBE-REMOVE
            .sensoryFeedback(PublicHaptics.detent, trigger: model.landed)
            .sensoryFeedback(trigger: model.crossed) { _, _ in PublicHaptics.detentCrossed }
            #if DEBUG && os(iOS)
            .overlay(alignment: .bottom) { HeadTunerPanel() }
            #endif
            .sensoryFeedback(PublicHaptics.drawerArmed, trigger: model.armed) { _, armed in armed }
            .toolbarTitleDisplayMode(.inline)
            #if os(iOS)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            #endif
            .toolbar {
                ToolbarItem(placement: .principal) {
                    PublicHeadDrum(model: model, width: drumWidth, readout: readout, pips: pips,
                                   readoutStatus: readoutStatus, title: title, titleFace: titleFace,
                                   reduceMotion: reduceMotion) {
                        move(to: model.detent == .compact ? .medium : .compact, velocity: 0, touched: true)
                    }
                    .highPriorityGesture(drag)
                }
                .sharedBackgroundVisibility(.hidden)
            }
    }

    private var page: some View {
        let pinned = model.pinned
        return ScrollView {
            LazyVStack(spacing: 0) {
                content
            }
            .visualEffect { content, proxy in
                // Cancels the page's own stretch past its top (where its content sits above 0), frame by frame.
                content.offset(y: pinned ? -max(0, proxy.frame(in: .scrollView(axis: .vertical)).minY) : 0)
            }
        }
        .contentMargins(.top, PublicHeadGeometry.lipRow - model.barInset, for: .scrollContent)
        .scrollEdgeEffectHidden(true, for: .top)
        .onScrollGeometryChange(for: PublicHeadOffset.self) {
            PublicHeadOffset(y: $0.contentOffset.y, top: -$0.contentInsets.top, height: $0.containerSize.height)
        } action: { old, offset in
            if old.top != offset.top { print("HEADTRACE page top \(old.top) -> \(offset.top) y \(offset.y) barInset \(model.barInset)") } // TRACE-REMOVE
            model.page = offset
            pulled(offset)
        }
        .onScrollPhaseChange { old, new, context in
            phased(from: old, to: new, velocity: context.velocity)
        }
        .background(PublicColor.ground)
        .modifier(PublicHeadTrack(model: model, part: .veil))
    }

    private var drawer: some View {
        ZStack(alignment: .top) {
            if HeadTune.live.slab == .stretch {
                PublicHeadStretchSlab(model: model, lip: activeLip)
                    .gesture(drag)
            } else {
                PublicHeadSurface(model: model, lip: activeLip)
                    .modifier(PublicHeadTrack(model: model, part: .surface))
                    .gesture(drag)
            }
            windows
            if !HeadProbe.skips("frost") { // PROBE-REMOVE
            PublicHeadBarFog(top: model.geometry.top)
                .modifier(PublicHeadTrack(model: model, part: .fog))
                .offset(y: -model.geometry.top)
                .allowsHitTesting(false)
            } // PROBE-REMOVE
            PublicHeadLip(model: model, tone: activeLip, name: title) { target in
                move(to: target, velocity: 0, touched: true)
            }
            .modifier(PublicHeadTrack(model: model, part: .lip))
            .highPriorityGesture(drag)
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    /// Both instruments in one layer that reaches up under the bar. The swap adds their light instead of stacking
    /// them, so whatever the two share holds still at full strength while only what differs dissolves.
    private var windows: some View {
        let lift = model.geometry.top
        return ZStack(alignment: .top) {
            mediumWindow
            if hasExpanded { expandedWindow.blendMode(HeadProbe.skips("swap") ? .normal : .plusLighter) } // PROBE-REMOVE
        }
        .padding(.top, lift)
        .compositingGroup()
        .offset(y: -lift)
    }

    private var mediumWindow: some View {
        let open = model.detent == .medium || (model.detent == .expanded && !hasExpanded)
        return medium
            .padding(.bottom, PublicHeadGeometry.openLipGap)
            .frame(maxWidth: .infinity)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.mediumHeight = $0 }
            .modifier(PublicHeadTrack(model: model, part: .medium))
            .gesture(drag)
            .allowsHitTesting(open)
            .accessibilityHidden(!open)
    }

    private var expandedWindow: some View {
        let geometry = model.geometry, open = model.detent == .expanded
        let fits = model.expandedHeight <= geometry.expandedShown + 1
        return ScrollView {
            expanded
                .padding(.bottom, PublicHeadGeometry.openLipGap)
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.expandedHeight = $0 }
        }
        .scrollDisabled(fits)
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .scrollEdgeEffectHidden(true, for: .all)
        .scrollClipDisabled()
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
            model.scrolled = max(0, y)
        }
        .frame(height: geometry.expandedShown)
        .modifier(PublicHeadTrack(model: model, part: .expanded))
        .gesture(drag, isEnabled: fits)
        .allowsHitTesting(open)
        .accessibilityHidden(!open)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                let start = dragStart ?? model.presented(at: .now)
                if dragStart == nil {
                    dragStart = start
                    model.flights = []
                    model.landingTask?.cancel()
                    model.landingTask = nil
                }
                hold(model.geometry.dragged(from: start, by: value.translation.height),
                     fromCompact: start <= PublicHeadGeometry.lipRow + 1)
            }
            .onEnded { value in
                dragStart = nil
                release(velocity: value.velocity.height)
            }
    }

    /// Moves the held drawer to `next`, clicking past detents. From compact, the lamp arms once the drawer is pulled
    /// far enough to open on release.
    private func hold(_ next: CGFloat, fromCompact: Bool) {
        if model.geometry.crosses(from: model.held ?? model.depth, to: next) {
            model.crossed += 1
            if HeadTune.live.crossGlint { glint() }
        }
        model.armed = fromCompact && next - PublicHeadGeometry.lipRow > PublicHeadGeometry.threshold
        withAnimation(PublicMotion.takeOver) { model.held = next }
    }

    /// Lets go of a held drawer: to the nearest detent or the next one along a flick, and open from compact once armed.
    private func release(velocity: CGFloat) {
        guard let depth = model.held else { return }
        var target = model.geometry.settle(depth: depth, velocity: velocity)
        if target == .compact, model.armed { target = .medium }
        model.armed = false
        move(to: target, velocity: velocity, touched: true)
    }

    /// A pull on the page's top drives the drawer as if the finger held the lip: the page's stretch is read back to
    /// the finger's travel and the page itself is pinned in place.
    private func pulled(_ offset: PublicHeadOffset) {
        guard model.pulling else { return }
        let travel = PublicHeadGeometry.unbanded(max(0, offset.top - offset.y), over: offset.height)
        hold(model.geometry.dragged(from: PublicHeadGeometry.lipRow, by: travel), fromCompact: true)
    }

    private func phased(from old: ScrollPhase, to new: ScrollPhase, velocity: CGVector?) {
        if new == .interacting, old != .interacting {
            // Only a touch on a page already resting on its top (or still pinned from the last pull) is a pull; a
            // touch that catches a fling's bounce scrolls the page.
            let atTop = model.page.y <= model.page.top + 0.5
            model.pulling = model.detent == .compact && atTop && (old == .idle || model.pinned)
            if model.pulling { model.pinned = true }
            return
        }
        if new == .idle { model.pinned = false }
        guard old == .interacting, new != .interacting, model.pulling else { return }
        model.pulling = false
        // The scroll view's velocity is positive while the offset grows (the page moving up).
        release(velocity: -PublicHeadGeometry.speed(velocity?.dy ?? 0))
    }

    private func move(to target: HeadDetent, velocity: CGFloat, touched: Bool) {
        let geometry = model.geometry, now = ContinuousClock.now
        let previousDetent = model.detent
        let from = model.shown, to = geometry.depth(target)
        let presentedFrom = model.presented(at: now)
        model.landingTask?.cancel()
        model.landingTask = nil
        model.detent = target
        if detent != target { detent = target }
        let settle = PublicHeadSettle(from: presentedFrom, to: to, velocity: velocity,
                                      endStop: target == .compact || target == geometry.detents.last,
                                      reduceMotion: reduceMotion)
        let flight = PublicHeadFlight(settle: settle, from: from, to: to, start: now)
        model.flights = model.held == nil ? model.flights.filter { !$0.isSettled(at: now) } + [flight] : [flight]
        withAnimation(settle.animation) {
            model.depth = to
            model.held = nil
        }
        if PublicHeadSettle.earnsDetentHaptic(from: previousDetent, to: target, touched: touched) {
            let delay = settle.landingDelay(from: presentedFrom, to: to)
            model.landingTask = Task {
                if delay > 0 {
                    try? await Task.sleep(for: .seconds(delay))
                }
                guard !Task.isCancelled else { return }
                model.landed += 1
                glint()
            }
        }
    }

    private func glint() {
        guard !reduceMotion else { return }
        model.flashes += 1
    }
}

public extension PublicHead where Expanded == EmptyView {
    init(detent: Binding<HeadDetent>, lip: LipTone, readout: String, pips: PublicReadoutPips? = nil,
         title: String, trailingItems: Int = 1, @ViewBuilder titleFace: () -> Title, @ViewBuilder medium: () -> Medium,
         @ViewBuilder content: () -> Content) {
        self.init(detent: detent, lip: lip, readout: readout, pips: pips, title: title, trailingItems: trailingItems,
                  titleFace: titleFace, medium: medium, expanded: { EmptyView() }, content: content)
    }
}

nonisolated struct PublicHeadOffset: Hashable, Sendable {
    var y: CGFloat
    /// The offset with the page resting on its top.
    var top: CGFloat
    var height: CGFloat
}

nonisolated struct PublicHeadFrame: Hashable, Sendable {
    var top: CGFloat
    var minY: CGFloat
    var screen: CGSize
}

struct PublicHeadSlide: ViewModifier, Animatable {
    enum Part: Hashable { case surface, stretch, medium, expanded, lip, veil, scrim, fog, lampOpen }

    var depth: CGFloat
    let stillDepth: CGFloat?
    let geometry: PublicHeadGeometry
    let part: Part
    var scrolled: CGFloat = 0

    nonisolated var animatableData: CGFloat {
        get { depth }
        set { depth = newValue }
    }

    func body(content: Content) -> some View {
        let place = stillDepth ?? depth
        let progress = geometry.progress(depth)
        switch part {
        case .surface: content.offset(y: place - PublicHeadSurface.height(geometry))
        case .stretch: content.frame(height: max(0, geometry.top + place), alignment: .bottom)
        case .medium:
            let shown = stillDepth == nil ? min(1, geometry.window(depth) / 12) : progress
            let swap = geometry.swap(depth)
            window(content, at: place, emerging: true)
                .opacity(shown * (1 - swap))
        case .expanded:
            window(content, at: place, emerging: false)
                .opacity(geometry.swap(depth))
        case .lip: content.offset(y: place - PublicHeadGeometry.lipRow)
        case .veil:
            let recede = HeadTune.live.recede * (progress + 0.5 * geometry.expandProgress(depth))
            content
                .blur(radius: HeadProbe.skips("veil") ? 0 : geometry.veilBlur(depth)) // PROBE-REMOVE
                .scaleEffect(1 - recede, anchor: .top)
        case .scrim: content.opacity(geometry.scrimOpacity(depth))
        case .fog:
            // Frost only while instrument is under the bar, and never at rest in compact.
            let swap = geometry.swap(depth)
            let under = max(0, -geometry.slide(depth)) * (1 - swap) + scrolled * swap
            content.opacity(Self.gate(progress) * min(1, under / 16))
        case .lampOpen: content.opacity(progress)
        }
    }

    /// How much of the instrument may show under the bar: none in compact, all once the drawer is a fifth open.
    static func gate(_ progress: Double) -> Double { min(1, progress / 0.2) }

    /// The instrument shows from under the bar (where the frost takes it) down to the foot, softening the foot's edge
    /// while it still uncovers instrument beyond it. Only the open part takes touches, so a tap below the foot reaches
    /// the scrim.
    private func window(_ content: Content, at depth: CGFloat, emerging: Bool) -> some View {
        let tallest = geometry.tallest, open = geometry.window(depth), slide = geometry.slide(depth)
        let length = emerging ? geometry.mediumShown : geometry.expandedShown
        let foot = min(HeadTune.live.footFeather, max(0, slide + length - open))
        return content
            .offset(y: slide)
            .frame(height: tallest, alignment: .top)
            .mask(alignment: .top) {
                HeadWindowMask(lift: geometry.top, gate: Self.gate(geometry.progress(depth)), open: open, foot: foot)
            }
            .contentShape(HeadOpening(height: open))
    }
}

/// The top `height` points of a view, the part of a window the drawer has opened.
nonisolated private struct HeadOpening: Shape {
    var height: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: min(rect.height, max(0, height))))
    }
}

/// What of the instrument shows: under the bar (`lift`) only once the drawer opens, all of it down to the foot, and
/// a soft last `foot` points while the foot is still uncovering it.
private struct HeadWindowMask: View {
    let lift: CGFloat
    let gate: Double
    let open: CGFloat
    let foot: CGFloat

    var body: some View {
        let open = max(0, open), foot = min(foot, open)
        VStack(spacing: 0) {
            // Squared so what is under the bar fades out ahead of the frost covering it, never showing through bare.
            PublicColor.black.opacity(gate * gate).frame(height: lift)
            PublicColor.black.frame(height: open - foot)
            LinearGradient(colors: [PublicColor.black, PublicColor.black.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: foot)
        }
        .fixedSize(horizontal: false, vertical: true)
        .offset(y: -lift)
    }
}

/// Frost behind the bar, like a sheet's soft scroll edge: whatever slides under the bar blurs and sinks into the slab
/// behind the buttons, then eases back to sharp over `fogSpill` points below them, so no edge marks where it ends.
struct PublicHeadBarFog: View {
    let top: CGFloat

    /// An ease-out tail: how much is left a quarter, half and three quarters of the way down the spill.
    private static let tail: [Double] = [0.84, 0.5, 0.16, 0]

    var body: some View {
        let tune = HeadTune.live, height = top + tune.fogSpill, edge = top / max(1, height)
        func fade(_ color: Color, _ head: [(Double, CGFloat)], at edgeStrength: Double) -> LinearGradient {
            let below = Self.tail.enumerated().map { index, left in
                Gradient.Stop(color: color.opacity(edgeStrength * left), location: edge + (1 - edge) * CGFloat(index + 1) / 4)
            }
            let above = head.map { Gradient.Stop(color: color.opacity($0.0), location: $0.1) }
            return LinearGradient(stops: above + [.init(color: color.opacity(edgeStrength), location: edge)] + below,
                                  startPoint: .top, endPoint: .bottom)
        }
        // Two frosts stack where both cover, so the blur deepens toward the top instead of stopping at one radius.
        return ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .mask(fade(PublicColor.black, [(1, 0), (1, edge * 0.7)], at: tune.fogReach))
            Rectangle()
                .fill(.ultraThinMaterial)
                .mask(LinearGradient(stops: [.init(color: PublicColor.black, location: 0),
                                             .init(color: PublicColor.black, location: edge * 0.6),
                                             .init(color: PublicColor.black.opacity(0), location: edge)],
                                     startPoint: .top, endPoint: .bottom))
            fade(PublicColor.slabTop, [(1, 0), (0.94, edge * 0.5)], at: tune.fogTint)
        }
        .frame(height: height)
        .environment(\.colorScheme, .dark)
    }
}

struct PublicHeadTrack: ViewModifier {
    let model: PublicHeadModel
    let part: PublicHeadSlide.Part
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // Only the frost reads the expanded scroll, so scrolling doesn't redraw every other part.
        content.modifier(PublicHeadSlide(depth: model.shown, stillDepth: reduceMotion ? model.shown : nil,
                                         geometry: model.geometry, part: part,
                                         scrolled: part == .fog ? model.scrolled : 0))
    }
}

struct PublicHeadSurface: View {
    let model: PublicHeadModel
    let lip: LipTone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func height(_ geometry: PublicHeadGeometry) -> CGFloat {
        geometry.screen + footHeight(geometry)
    }

    static func footHeight(_ geometry: PublicHeadGeometry) -> CGFloat {
        geometry.top + geometry.tallest + PublicHeadGeometry.lipRow
    }

    private static let footClip = UnevenRoundedRectangle(bottomLeadingRadius: PublicRadius.head,
                                                         bottomTrailingRadius: PublicRadius.head)

    /// One surface, one bevel: lit like the compact head at the foot, flat slab above it, slid whole.
    var body: some View {
        let geometry = model.geometry
        let height = Self.height(geometry), band = geometry.top + PublicHeadGeometry.lipRow
        let start = max(0, (height - band) / height)
        let paint = PublicPaint.linear(angle: 180, stops: [
            .init(color: Color(rgba: 0x2C2E32FF), location: start),
            .init(color: Color(rgba: 0x25272BFF), location: start + (1 - start) * 0.42),
            .init(color: Color(rgba: 0x1C1D20FF), location: 1),
        ])
        return ZStack(alignment: .bottom) {
            PublicSurface(shape: PublicSurface.head.shape, paints: [paint], shadows: PublicSurface.head.shadows)
                .equatable()
            if let color = lip.spillColor, !HeadProbe.skips("spill") { // PROBE-REMOVE
                PublicHeadSpill(model: model, geometry: geometry, color: color, reduceMotion: reduceMotion)
                    .clipShape(Self.footClip)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: height)
        .contentShape(Self.footClip)
        .accessibilityHidden(true)
    }
}

/// One surface that grows with the drawer, its light spread over whatever of it shows.
struct PublicHeadStretchSlab: View {
    let model: PublicHeadModel
    let lip: LipTone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let shape = UnevenRoundedRectangle(bottomLeadingRadius: PublicRadius.head,
                                                      bottomTrailingRadius: PublicRadius.head)
    private static let paint = LinearGradient(stops: [.init(color: Color(rgba: 0x2C2E32FF), location: 0),
                                                      .init(color: Color(rgba: 0x25272BFF), location: 0.42),
                                                      .init(color: Color(rgba: 0x1C1D20FF), location: 1)],
                                              startPoint: .top, endPoint: .bottom)
    /// The foot's shadow and bevel are drawn once at a fixed height and ride the foot; only the plain gradient body
    /// is resized while the drawer moves.
    private static let foot: CGFloat = 140
    private static let footShadow = PublicSurface(shape: PublicSurface.head.shape, paints: [],
                                                  shadows: PublicSurface.head.shadows.filter { !$0.inset })
    private static let footBevel = PublicSurface(shape: PublicSurface.head.shape, paints: [],
                                                 shadows: PublicSurface.head.shadows.filter(\.inset))

    var body: some View {
        let geometry = model.geometry
        ZStack(alignment: .bottom) {
            Self.footShadow.equatable().frame(height: Self.foot)
            Self.shape.fill(Self.paint)
            Self.footBevel.equatable()
                .frame(height: Self.foot)
                .mask(LinearGradient(colors: [PublicColor.black.opacity(0), PublicColor.black],
                                     startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.5)))
            if let color = lip.spillColor, !HeadProbe.skips("spill") { // PROBE-REMOVE
                PublicHeadSpill(model: model, geometry: geometry, color: color, reduceMotion: reduceMotion)
                    .clipShape(Self.shape)
                    .allowsHitTesting(false)
            }
        }
        .modifier(PublicHeadTrack(model: model, part: .stretch))
        .contentShape(Self.shape)
        .frame(height: PublicHeadSurface.height(geometry), alignment: .top)
        .offset(y: -geometry.top)
        .accessibilityHidden(true)
    }
}

/// The lamp's light on the foot: it brightens with the drawer and flashes on clicks without swapping views.
struct PublicHeadSpill: View {
    let model: PublicHeadModel
    let geometry: PublicHeadGeometry
    let color: Color
    let reduceMotion: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            PublicHeadLampSpill(depth: model.shown, geometry: geometry, color: color,
                                armed: false, glinting: false, reduceMotion: reduceMotion)
            if !reduceMotion {
                PublicHeadLampSpill(depth: model.shown, geometry: geometry, color: color,
                                    armed: true, glinting: false, reduceMotion: false)
                    .opacity(model.armed ? 1 : 0)
                    .animation(HeadTune.timed(PublicMotion.light), value: model.armed)
                PublicHeadLampSpill(depth: model.shown, geometry: geometry, color: color,
                                    armed: false, glinting: true, reduceMotion: false)
                    .modifier(HeadFlash(trigger: model.flashes))
            }
        }
    }
}

/// A flash that lights at once and fades over the tune's flash length, restarted by each new trigger.
struct HeadFlash: ViewModifier {
    let trigger: Int

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, value in
            view.opacity(value)
        } keyframes: { _ in
            LinearKeyframe(HeadTune.live.flashPeak, duration: 0.04 / HeadTune.speed)
            CubicKeyframe(0.0, duration: HeadTune.live.flashLength / HeadTune.speed)
        }
    }
}

/// One lamp for the life of the head: lit layers fade in over it (open with the drawer, armed while a pull will open
/// it, a flash on each click) instead of the lamp being replaced at every state change.
struct PublicHeadSteadyLamp: View {
    let model: PublicHeadModel
    let tone: LipTone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            tone.lamp(for: .rest, reduceMotion: reduceMotion).equatable()
            tone.lamp(for: .open, reduceMotion: reduceMotion).equatable()
                .modifier(PublicHeadTrack(model: model, part: .lampOpen))
            if !reduceMotion {
                tone.lamp(for: .armed, reduceMotion: false).equatable()
                    .opacity(model.armed ? 1 : 0)
                    .animation(HeadTune.timed(PublicMotion.light), value: model.armed)
                tone.lamp(for: .glint, reduceMotion: false).equatable()
                    .modifier(HeadFlash(trigger: model.flashes))
            }
        }
        .frame(width: LipLamp.lamp.width, height: LipLamp.lamp.height)
        .frame(width: LipLamp.slot.width, height: LipLamp.slot.height)
        .accessibilityElement()
        .accessibilityLabel(tone.accessibilityLabel)
    }
}

private struct PublicHeadLampSpill: View, Animatable {
    var depth: CGFloat
    let geometry: PublicHeadGeometry
    let color: Color
    let armed: Bool
    let glinting: Bool
    let reduceMotion: Bool

    nonisolated var animatableData: CGFloat {
        get { depth }
        set { depth = newValue }
    }

    var body: some View {
        let spill = geometry.lampSpill(depth, armed: armed, glinting: glinting, reduceMotion: reduceMotion)
        Canvas { context, size in
            let rect = CGRect(x: (size.width - spill.width) / 2, y: size.height - spill.height,
                              width: spill.width, height: spill.height)
            guard rect.width > 0, rect.height > 0 else { return }
            var draw = context
            draw.translateBy(x: rect.midX, y: rect.midY)
            draw.scaleBy(x: rect.width / 2, y: rect.height / 2)
            let gradient = Gradient(stops: [
                .init(color: color.opacity(spill.opacity), location: 0),
                .init(color: color.opacity(spill.opacity * 0.45), location: 0.5),
                .init(color: color.opacity(0), location: 1),
            ])
            draw.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                      with: .radialGradient(gradient, center: .zero, startRadius: 0, endRadius: 1))
        }
        .frame(maxWidth: .infinity)
        .frame(height: PublicLampSpill.glint.height)
    }
}

struct PublicHeadScrim: View {
    let model: PublicHeadModel

    var body: some View {
        PublicColor.black
            .ignoresSafeArea()
            .modifier(PublicHeadTrack(model: model, part: .scrim))
            .contentShape(Rectangle())
            .allowsHitTesting(model.detent != .compact)
            .accessibilityHidden(true)
    }
}

struct PublicHeadDrum<Title: View>: View {
    let model: PublicHeadModel
    let width: CGFloat
    let readout: String
    let pips: PublicReadoutPips?
    var readoutStatus: PublicHeadReadout?
    let title: String
    let titleFace: Title
    let reduceMotion: Bool
    let toggle: () -> Void

    var body: some View {
        let turn: Double = model.showsTitle ? 1 : 0
        Button(action: toggle) {
            ZStack {
                PublicLCD(text: readout, pips: pips, readoutStatus: readoutStatus)
                    .modifier(PublicHeadDrumFace(turn: turn, face: .readout, still: reduceMotion))
                titleFace
                    .padding(.top, 2)
                    .frame(height: 36)
                    .modifier(PublicHeadDrumFace(turn: turn, face: .title, still: reduceMotion))
            }
            .frame(width: width, height: PublicHeadGeometry.strip)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { model.stripBottom = $0 }
            .contentShape(Rectangle())
            .animation(HeadTune.timed(reduceMotion ? PublicMotion.headDrumFade : PublicMotion.headDrum), value: turn)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(PublicHaptics.selection, trigger: model.showsTitle) { _, _ in
            model.held != nil && !model.pulling
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(model.detent == .compact ? readoutStatus?.accessibilityValue ?? readout.lowercased() : "Expanded")
        .accessibilityHint("Opens and closes the head")
    }
}

struct PublicHeadDrumFace: ViewModifier, Animatable {
    enum Face { case readout, title }

    static let blur: CGFloat = 2.4

    var turn: Double
    let face: Face
    let still: Bool

    nonisolated var animatableData: Double {
        get { turn }
        set { turn = newValue }
    }

    func body(content: Content) -> some View {
        let radians = still ? 0 : (face == .readout ? turn : turn - 1) * .pi / 2
        let shown = face == .readout ? 1 - turn : turn
        content
            .blur(radius: Self.blur * pow(sin(radians), 2))
            .opacity(still ? shown : pow(max(0, cos(radians)), 1.5))
            .modifier(PublicHeadDrumProjection(radians: radians, depth: PublicHeadGeometry.strip / 2))
    }
}

struct PublicHeadDrumProjection: GeometryEffect {
    nonisolated static let eyeDistance: CGFloat = 480

    let radians: Double
    let depth: CGFloat

    nonisolated var animatableData: EmptyAnimatableData {
        get { EmptyAnimatableData() }
        set {}
    }

    nonisolated func effectValue(size: CGSize) -> ProjectionTransform {
        let sine = CGFloat(sin(radians)), cosine = CGFloat(cos(radians))
        var turn = ProjectionTransform()
        turn.m22 = cosine
        turn.m23 = -sine / Self.eyeDistance
        turn.m32 = -depth * sine
        turn.m33 = 1 + depth * (1 - cosine) / Self.eyeDistance
        let center = CGAffineTransform(translationX: size.width / 2, y: size.height / 2)
        return ProjectionTransform(center.inverted()).concatenating(turn).concatenating(ProjectionTransform(center))
    }
}

struct PublicHeadLip: View {
    let model: PublicHeadModel
    let tone: LipTone
    let name: String
    let move: (HeadDetent) -> Void

    var body: some View {
        Button {
            move(model.detent == .compact ? .medium : .compact)
        } label: {
            PublicHeadSteadyLamp(model: model, tone: tone)
                .padding(.top, 6)
                .padding(.bottom, 2)
                .frame(width: LipLamp.slot.width + PublicMetric.tap)
                .contentShape(Rectangle().inset(by: -8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue("\(model.detent.rawValue.capitalized), \(tone.accessibilityLabel)")
        .accessibilityAdjustableAction { direction in
            let detents = model.geometry.detents
            guard let index = detents.firstIndex(of: model.detent) else { return }
            switch direction {
            case .increment: if index + 1 < detents.count { move(detents[index + 1]) }
            case .decrement: if index > 0 { move(detents[index - 1]) }
            @unknown default: break
            }
        }
    }
}
