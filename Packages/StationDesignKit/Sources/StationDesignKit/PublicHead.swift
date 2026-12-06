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
    var detent = HeadDetent.compact
    var depth = PublicHeadGeometry.lipRow
    var held: CGFloat?
    var pulling = false
    var pull: CGFloat = 0
    @ObservationIgnored var pullTop: CGFloat = 0
    @ObservationIgnored var inset: CGFloat = 0
    var armed = false
    var glinting = false
    var landed = 0
    var crossed = 0
    @ObservationIgnored var flights: [PublicHeadFlight] = []
    @ObservationIgnored var landingTask: Task<Void, Never>?
    @ObservationIgnored var glintTask: Task<Void, Never>?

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

    var showsTitle: Bool {
        if pulling { return armed }
        if let held { return geometry.progress(held) >= 0.5 }
        return detent != .compact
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
            .onDisappear {
                model.landingTask?.cancel()
                model.glintTask?.cancel()
            }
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
                }
                .sharedBackgroundVisibility(.hidden)
            }
    }

    private var page: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                content
            }
        }
        .contentMargins(.top, PublicHeadGeometry.lipRow - model.barInset, for: .scrollContent)
        .scrollEdgeEffectHidden(true, for: .top)
        .onScrollGeometryChange(for: PublicHeadOffset.self) {
            PublicHeadOffset(y: $0.contentOffset.y, inset: $0.contentInsets.top)
        } action: { _, offset in
            if !model.pulling { model.inset = offset.inset }
            pulled(offset)
        }
        .onScrollPhaseChange { old, new, context in
            released(from: old, to: new, velocity: context.velocity)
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
            mediumWindow
            if hasExpanded { expandedWindow }
            PublicHeadLip(model: model, tone: activeLip, name: title) { target in
                move(to: target, velocity: 0, touched: true)
            }
            .modifier(PublicHeadTrack(model: model, part: .lip))
            .highPriorityGesture(drag)
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var mediumWindow: some View {
        let open = model.detent == .medium || (model.detent == .expanded && !hasExpanded)
        return medium
            .padding(.bottom, PublicHeadGeometry.openLipGap)
            .frame(maxWidth: .infinity)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.mediumHeight = $0 }
            .modifier(PublicHeadTrack(model: model, part: .medium))
            .contentShape(Rectangle())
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
        .frame(height: geometry.expandedShown)
        .modifier(PublicHeadTrack(model: model, part: .expanded))
        .contentShape(Rectangle())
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
                let next = model.geometry.dragged(from: start, by: value.translation.height)
                if model.geometry.crosses(from: model.held ?? start, to: next) {
                    model.crossed += 1
                    if HeadTune.live.crossGlint { glint() }
                }
                withAnimation(PublicMotion.takeOver) { model.held = next }
            }
            .onEnded { value in
                let depth = model.held ?? model.depth
                dragStart = nil
                let velocity = value.velocity.height
                move(to: model.geometry.settle(depth: depth, velocity: velocity), velocity: velocity, touched: true)
            }
    }

    private func pulled(_ offset: PublicHeadOffset) {
        guard model.pulling, model.detent == .compact else { return }
        let pull = max(0, model.pullTop - offset.y)
        guard model.pull != pull else { return }
        model.pull = pull
        model.armed = pull > PublicHeadGeometry.threshold
        withAnimation(PublicMotion.takeOver) { model.held = pull > 0 ? model.geometry.pulled(pull) : nil }
    }

    private func released(from old: ScrollPhase, to new: ScrollPhase, velocity: CGVector?) {
        if new == .interacting, old != .interacting {
            model.pulling = model.detent == .compact
            model.pullTop = -model.inset
            return
        }
        guard old == .interacting, new != .interacting, model.pulling else { return }
        model.pulling = false
        model.armed = false
        // The scroll view's velocity is positive while the offset grows (the page moving up).
        let downward = -PublicHeadGeometry.speed(velocity?.dy ?? 0)
        let pull = model.pull
        model.pull = 0
        guard model.held != nil else { return }
        move(to: PublicHeadGeometry.opens(pull: pull, velocity: downward) ? .medium : .compact, velocity: downward, touched: true)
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
        model.glintTask?.cancel()
        model.glinting = true
        model.glintTask = Task {
            try? await Task.sleep(for: .milliseconds(120 / HeadTune.speed))
            guard !Task.isCancelled else { return }
            withAnimation(HeadTune.timed(PublicMotion.lipGlintFade)) {
                model.glinting = false
            }
        }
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
    var inset: CGFloat
}

nonisolated struct PublicHeadFrame: Hashable, Sendable {
    var top: CGFloat
    var minY: CGFloat
    var screen: CGSize
}

struct PublicHeadSlide: ViewModifier, Animatable {
    enum Part: Hashable { case surface, stretch, shortFoot, tallFoot, medium, expanded, lip, veil, scrim }

    var depth: CGFloat
    let stillDepth: CGFloat?
    let geometry: PublicHeadGeometry
    let part: Part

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
        case .shortFoot: content.opacity(1 - progress)
        case .tallFoot: content.opacity(geometry.swap(depth))
        case .medium:
            let shown = stillDepth == nil ? min(1, geometry.window(depth) / 12) : progress
            let swap = geometry.swap(depth)
            window(content, at: place, emerging: true)
                .opacity(shown * (1 - swap))
                .blur(radius: HeadTune.live.swapBlur * swap)
        case .expanded:
            let swap = geometry.swap(depth)
            window(content, at: place, emerging: false)
                .opacity(swap)
                .blur(radius: swap > 0 && swap < 1 ? HeadTune.live.swapBlur * (1 - swap) : 0)
        case .lip: content.offset(y: place - PublicHeadGeometry.lipRow)
        case .veil:
            let recede = HeadTune.live.recede * (progress + 0.5 * geometry.expandProgress(depth))
            content
                .blur(radius: geometry.veilBlur(depth))
                .scaleEffect(1 - recede, anchor: .top)
        case .scrim: content.opacity(geometry.scrimOpacity(depth))
        }
    }

    /// The instrument shows through the opening between the bar and the foot. Feathered edges soften the bar's edge
    /// while the instrument comes out from under it, and the foot's edge while it uncovers the expanded instrument.
    @ViewBuilder
    private func window(_ content: Content, at depth: CGFloat, emerging: Bool) -> some View {
        let tune = HeadTune.live, tallest = geometry.tallest, open = geometry.window(depth)
        let top = tune.topFeather * (1 - geometry.progress(depth))
        let foot = tune.footFeather * sin(.pi * geometry.expandProgress(depth))
        if top < 0.5 && foot < 0.5 {
            content
                .offset(y: geometry.slide(depth) - (open - tallest))
                .frame(height: tallest, alignment: .top)
                .clipped()
                .offset(y: open - tallest)
                .frame(height: tallest, alignment: .top)
                .clipped()
        } else {
            let moved = content.offset(y: geometry.slide(depth)).frame(height: tallest, alignment: .top)
            ZStack(alignment: .top) {
                moved.mask(alignment: .top) { HeadFeather(open: open, top: top, foot: foot) }
                if emerging && tune.edgeBlur > 0.5 && top > 0.5 {
                    moved
                        .blur(radius: tune.edgeBlur)
                        .mask(alignment: .top) { HeadBlurBand(open: open, band: top) }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(height: tallest, alignment: .top)
        }
    }
}

private struct HeadFeather: View {
    let open: CGFloat
    let top: CGFloat
    let foot: CGFloat

    var body: some View {
        let height = max(0, open), top = min(top, height / 2), foot = min(foot, height / 2)
        VStack(spacing: 0) {
            LinearGradient(colors: [PublicColor.black.opacity(0), PublicColor.black], startPoint: .top, endPoint: .bottom)
                .frame(height: top)
            PublicColor.black.frame(height: max(0, height - top - foot))
            LinearGradient(colors: [PublicColor.black, PublicColor.black.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: foot)
        }
        .frame(height: height, alignment: .top)
    }
}

/// Where the blurred copy shows: strongest just under the bar, gone by the end of the feather.
private struct HeadBlurBand: View {
    let open: CGFloat
    let band: CGFloat

    var body: some View {
        LinearGradient(stops: [.init(color: PublicColor.black.opacity(0), location: 0),
                               .init(color: PublicColor.black, location: 0.25),
                               .init(color: PublicColor.black.opacity(0), location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: min(band, max(0, open)))
    }
}

struct PublicHeadTrack: ViewModifier {
    let model: PublicHeadModel
    let part: PublicHeadSlide.Part
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.modifier(PublicHeadSlide(depth: model.shown, stillDepth: reduceMotion ? model.shown : nil,
                                         geometry: model.geometry, part: part))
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

    private static let insetFoot = PublicSurface(shape: PublicSurface.head.shape, paints: PublicSurface.head.paints,
                                                 shadows: PublicSurface.head.shadows.filter(\.inset))
    private static let footClip = UnevenRoundedRectangle(bottomLeadingRadius: PublicRadius.head,
                                                         bottomTrailingRadius: PublicRadius.head)

    var body: some View {
        if HeadTune.live.slab == .rigid { rigid } else { layered }
    }

    /// One surface, one bevel: lit like the compact head at the foot, flat slab above it.
    private var rigid: some View {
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
            if let color = lip.spillColor {
                PublicHeadLampSpill(depth: model.shown, geometry: geometry, color: color,
                                    armed: model.armed, glinting: model.glinting, reduceMotion: reduceMotion)
                    .clipShape(Self.footClip)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: height)
        .contentShape(Self.footClip)
        .accessibilityHidden(true)
    }

    private var layered: some View {
        let geometry = model.geometry
        return VStack(spacing: 0) {
            PublicColor.slabTop
                .frame(height: geometry.screen)
                .zIndex(1)
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    PublicColor.slabTop
                        .zIndex(1)
                    PublicSurface.head.equatable()
                        .frame(height: geometry.top + geometry.mediumShown + PublicHeadGeometry.lipRow)
                }
                if geometry.expandedShown > geometry.mediumShown {
                    Self.insetFoot.equatable()
                        .modifier(PublicHeadTrack(model: model, part: .tallFoot))
                }
                Self.insetFoot.equatable()
                    .frame(height: geometry.top + PublicHeadGeometry.lipRow)
                    .modifier(PublicHeadTrack(model: model, part: .shortFoot))
                if let color = lip.spillColor {
                    PublicHeadLampSpill(depth: model.shown, geometry: geometry, color: color,
                                        armed: model.armed, glinting: model.glinting, reduceMotion: reduceMotion)
                        .clipShape(Self.footClip)
                        .allowsHitTesting(false)
                }
            }
            .frame(height: Self.footHeight(geometry))
        }
        .frame(height: Self.height(geometry), alignment: .top)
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

    var body: some View {
        let geometry = model.geometry
        ZStack(alignment: .bottom) {
            Self.shape
                .fill(Self.paint
                    .shadow(.inner(color: Color(rgba: 0xFFFFFF29), radius: 0, x: 0, y: -1))
                    .shadow(.inner(color: Color(rgba: 0x00000066), radius: 3, x: 0, y: -4))
                    .shadow(.drop(color: Color(rgba: 0x000000FF), radius: 0, x: 0, y: 1))
                    .shadow(.drop(color: Color(rgba: 0x000000B0), radius: 18, x: 0, y: 18)))
            if let color = lip.spillColor {
                PublicHeadLampSpill(depth: model.shown, geometry: geometry, color: color,
                                    armed: model.armed, glinting: model.glinting, reduceMotion: reduceMotion)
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

    private var lampState: LipLamp.State {
        if model.glinting { return .glint }
        if model.armed { return .armed }
        if model.detent != .compact { return .open }
        return .rest
    }

    var body: some View {
        Button {
            move(model.detent == .compact ? .medium : .compact)
        } label: {
            LipLamp(tone: tone, state: lampState)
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
