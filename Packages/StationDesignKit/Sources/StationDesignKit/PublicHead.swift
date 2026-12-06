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
    var armed = false
    /// While the drawer settles up into medium, what shows past medium holds at medium, so the spring's overshoot
    /// never starts the swap to the expanded instrument.
    var ceiling: CGFloat?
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
        let title = held.map { geometry.progress($0) >= 0.5 } ?? (detent != .compact)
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
            .background(HeadFrameMeter()) // PROBE-REMOVE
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
        ScrollView {
            LazyVStack(spacing: 0) {
                content
            }
            .modifier(PublicHeadTrack(model: model, part: .recede))
        }
        .contentMargins(.top, PublicHeadGeometry.lipRow - model.barInset, for: .scrollContent)
        .scrollEdgeEffectHidden(true, for: .top)
        .onScrollPhaseChange { old, new, context in // PROBE-REMOVE
            HeadProbe.page(old, new, context.geometry, velocity: context.velocity, detent: model.detent) {
                move(to: $0, velocity: 0, touched: false)
            }
        } // PROBE-REMOVE
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.top } action: { HeadProbe.inset($0, $1) } // PROBE-REMOVE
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
            PublicHeadFrost()
                .modifier(PublicHeadTrack(model: model, part: .fog))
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

    /// Both instruments in one layer below the bar. The swap adds their light instead of stacking them, so whatever
    /// the two share holds still at full strength while only what differs dissolves.
    private var windows: some View {
        ZStack(alignment: .top) {
            mediumWindow
            if hasExpanded { expandedWindow.blendMode(HeadProbe.skips("swap") ? .normal : .plusLighter) } // PROBE-REMOVE
        }
        .compositingGroup()
    }

    private var mediumWindow: some View {
        let open = model.detent == .medium || (model.detent == .expanded && !hasExpanded)
        return medium
            .padding(.top, PublicHeadGeometry.band)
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
                .padding(.top, PublicHeadGeometry.band)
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
        if model.ceiling != nil { model.ceiling = nil }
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

    private func move(to target: HeadDetent, velocity: CGFloat, touched: Bool) {
        let geometry = model.geometry, now = ContinuousClock.now
        let previousDetent = model.detent
        let from = model.shown, to = geometry.depth(target)
        let presentedFrom = model.presented(at: now)
        model.landingTask?.cancel()
        model.landingTask = nil
        model.detent = target
        model.ceiling = target == .medium && presentedFrom < to ? to : nil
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

nonisolated struct PublicHeadFrame: Hashable, Sendable {
    var top: CGFloat
    var minY: CGFloat
    var screen: CGSize
}

struct PublicHeadSlide: ViewModifier, Animatable {
    enum Part: Hashable { case surface, stretch, medium, expanded, lip, veil, recede, scrim, fog, lampOpen }

    var depth: CGFloat
    let stillDepth: CGFloat?
    let geometry: PublicHeadGeometry
    let part: Part
    var ceiling: CGFloat = .infinity
    var scrolled: CGFloat = 0

    nonisolated var animatableData: CGFloat {
        get { depth }
        set { depth = newValue }
    }

    func body(content: Content) -> some View {
        let place = stillDepth ?? depth
        // The drawer itself moves with `depth`; what shows past medium (the swap, the backdrop) keys on `level`.
        let level = min(depth, ceiling)
        let progress = geometry.progress(depth)
        switch part {
        case .surface: content.offset(y: place - PublicHeadSurface.height(geometry))
        case .stretch: content.frame(height: max(0, geometry.top + place), alignment: .bottom)
        case .medium:
            let shown = stillDepth == nil ? min(1, geometry.window(depth) / 12) : progress
            window(content, at: place, emerging: true)
                .opacity(shown * (1 - geometry.swap(level)))
        case .expanded:
            window(content, at: place, emerging: false)
                .opacity(geometry.swap(level))
        case .lip: content.offset(y: place - PublicHeadGeometry.lipRow)
        case .veil:
            content.blur(radius: HeadProbe.skips("veil") ? 0 : geometry.veilBlur(level)) // PROBE-REMOVE
        case .recede:
            // Scales the page's content inside its scroll view, toward the visible bottom: scaling the scroll view
            // itself makes it re-read its safe area every frame, shifting and re-laying out the whole page.
            let scale = 1 - HeadTune.live.recede * (geometry.progress(level) + 0.5 * geometry.expandProgress(level))
            content.visualEffect { content, proxy in
                let bottom = proxy.bounds(of: .scrollView(axis: .vertical))?.maxY ?? proxy.size.height
                return content.scaleEffect(scale, anchor: UnitPoint(x: 0.5, y: bottom / max(1, proxy.size.height)))
            }
        case .scrim: content.opacity(geometry.scrimOpacity(level))
        case .fog:
            // Frost only while instrument moves up through the band, and only as deep as the drawer has opened.
            let swap = geometry.swap(level)
            let under = max(0, -geometry.slide(depth)) * (1 - swap) + scrolled * swap
            content
                .frame(height: min(PublicHeadGeometry.band, geometry.window(place)), alignment: .top)
                .clipped()
                .opacity(min(1, under / 16))
        case .lampOpen: content.opacity(progress)
        }
    }

    /// The instrument shows below the bar down to the foot: it dissolves through the frost band as it rises toward
    /// the bar, and softens at the foot while there is more of it than the drawer has opened. Only the open part takes
    /// touches, so a tap below the foot reaches the scrim.
    private func window(_ content: Content, at depth: CGFloat, emerging: Bool) -> some View {
        let tallest = geometry.tallest, open = geometry.window(depth), slide = geometry.slide(depth)
        let length = emerging ? geometry.mediumHeight : geometry.expandedHeight
        let foot = min(HeadTune.live.footFeather, max(0, slide + length - open))
        return content
            .offset(y: slide)
            .frame(height: tallest, alignment: .top)
            .mask(alignment: .top) { HeadWindowMask(open: open, foot: foot) }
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

/// What of the instrument shows: none at the bar, rising through the frost band to all of it, down to the foot, and
/// fading over the last `foot` points while the foot is still uncovering more.
private struct HeadWindowMask: View {
    let open: CGFloat
    let foot: CGFloat

    var body: some View {
        let open = max(0, open), foot = min(max(0, foot), open), band = PublicHeadGeometry.band
        let marks = [0, band / 4, band / 2, band * 3 / 4, band, open - foot, open].filter { $0 >= 0 && $0 <= open }.sorted()
        let stops = marks.map { y in
            Gradient.Stop(color: PublicColor.black.opacity(PublicHeadFrost.rise(y) * (foot > 0 ? min(1, (open - y) / foot) : 1)),
                          location: open > 0 ? y / open : 0)
        }
        LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
            .frame(height: open)
    }
}

/// Frost in the band under the bar, like a sheet's soft scroll edge: instrument rising toward the bar blurs as it
/// fades, so it dissolves into the slab below the buttons instead of meeting them at a line. Clear at both ends of
/// the band, so it never marks the slab where nothing passes under it.
struct PublicHeadFrost: View {
    /// How much of the instrument shows at `y` points below the bar: none at the bar, all of it past the band.
    static func rise(_ y: CGFloat) -> Double {
        let band = PublicHeadGeometry.band
        guard band > 0 else { return 1 }
        let t = Double(min(1, max(0, y / band)))
        return t * t * (3 - 2 * t)
    }

    var body: some View {
        let reach = Double(HeadTune.live.fogReach)
        Rectangle()
            .fill(.ultraThinMaterial)
            .mask(LinearGradient(stops: [.init(color: PublicColor.black.opacity(0), location: 0),
                                         .init(color: PublicColor.black.opacity(reach), location: 0.3),
                                         .init(color: PublicColor.black.opacity(reach * 0.5), location: 0.65),
                                         .init(color: PublicColor.black.opacity(0), location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(height: PublicHeadGeometry.band)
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
                                         geometry: model.geometry, part: part, ceiling: model.ceiling ?? .infinity,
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
            model.held != nil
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
