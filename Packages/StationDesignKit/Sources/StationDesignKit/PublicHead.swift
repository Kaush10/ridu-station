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
    func publicHeadReadout(_ readout: PublicHeadReadout?) -> some View {
        preference(key: PublicHeadReadoutPreference.self, value: readout)
    }
}

private struct PublicHeadPreference: PreferenceKey {
    static let defaultValue: PublicHeadModel? = nil

    static func reduce(value: inout PublicHeadModel?, nextValue: () -> PublicHeadModel?) {
        value = nextValue() ?? value
    }
}

@Observable final class PublicHeadModel: Equatable {
    nonisolated static func == (lhs: PublicHeadModel, rhs: PublicHeadModel) -> Bool { lhs === rhs }

    var detent = HeadDetent.compact { didSet { turnDrum() } }
    var depth = PublicHeadGeometry.lipRow
    var held: CGFloat? {
        didSet {
            let dragging = held != nil
            if dragging != isDragging { isDragging = dragging }
            turnDrum()
        }
    }
    var armed = false
    /// While the drawer settles up into medium, what shows past medium holds at medium, so the spring's overshoot
    /// never starts the swap to the expanded instrument.
    var capped = false
    var scrollRise: CGFloat = 0
    private(set) var landed = 0
    private(set) var crossed = 0
    var flashes = 0
    /// Stored, not derived from `held`, so the bar and windows redraw on drag start/end instead of every drag frame.
    private(set) var showsTitle = false
    private(set) var isDragging = false
    @ObservationIgnored var flights: [PublicHeadFlight] = []
    @ObservationIgnored var landingTask: Task<Void, Never>?
    @ObservationIgnored var dragStart: CGFloat?

    var mediumHeight: CGFloat = 0
    var expandedHeight: CGFloat = 0
    var barBottom: CGFloat?
    var frame = PublicHeadFrame(viewport: .zero, safeTop: 0, bottomInset: 0, barBottom: nil)

    var geometry: PublicHeadGeometry {
        PublicHeadGeometry(mediumHeight: mediumHeight, expandedHeight: expandedHeight, top: frame.top, screen: frame.height)
    }

    var shown: CGFloat { held ?? depth }

    /// Where the drawer is drawn: settles in flight add up, as interpolating springs do.
    func presented(at now: ContinuousClock.Instant) -> CGFloat {
        held ?? flights.reduce(depth) { $0 + $1.depth(at: now) - $1.to }
    }

    func hold(_ next: CGFloat, fromCompact: Bool, reduceMotion: Bool) {
        if capped { capped = false }
        if geometry.crosses(from: shown, to: next) {
            crossed += 1
            if HeadTune.live.crossGlint { glint(reduceMotion: reduceMotion) }
        }
        armed = fromCompact && next - PublicHeadGeometry.lipRow > PublicHeadGeometry.threshold
        if held != next {
            withAnimation(PublicMotion.takeOver) { held = next }
        }
    }

    func scheduleLanding(after delay: TimeInterval, reduceMotion: Bool) {
        landingTask = Task {
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            guard !Task.isCancelled else { return }
            landed += 1
            glint(reduceMotion: reduceMotion)
        }
    }

    private func glint(reduceMotion: Bool) {
        guard !reduceMotion else { return }
        flashes += 1
    }

    private func turnDrum() {
        let title = held.map { geometry.progress($0) >= 0.5 } ?? (detent != .compact)
        if title != showsTitle { showsTitle = title }
    }
}

/// The host keeps the bar's other items in native `ToolbarItem`s (the sidebar button, the page's action); the head
/// takes the bar's centre. `trailingItems` is how many 44 pt items sit trailing, so the readout fills the bar between
/// them.
public struct PublicHead<Title: View, Medium: View, Expanded: View, Content: View, Pinned: View>: View {
    @Binding private var detent: HeadDetent
    private let lip: LipTone
    private let readout: String
    private let pips: PublicReadoutPips?
    private let title: String
    private let pageScrollIdentifier: String?
    private let pageContentOwnsLayout: Bool
    private let recedeProgress: CGFloat
    private let titleFace: Title
    private let interactiveTitle: Bool
    private let trailingItems: Int
    private let medium: Medium
    private let expanded: Expanded
    private let content: Content
    private let pinned: Pinned
    @State private var model = PublicHeadModel()
    @State private var readoutStatus: PublicHeadReadout?
    @State private var latchedTop: CGFloat?
    @State private var viewportMinY: CGFloat?
    @State private var safeMinY: CGFloat?
    @State private var expandedScroll = ScrollPosition(edge: .top)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `pinned` stays put under the lip while the page scrolls, and the page's pinned section headers pin under it.
    /// Its height is part of the page's top inset at all times, so it never shifts the page as it appears.
    public init(detent: Binding<HeadDetent>, lip: LipTone, readout: String, pips: PublicReadoutPips? = nil,
                title: String, trailingItems: Int = 1, pageScrollIdentifier: String? = nil,
                recedeProgress: CGFloat = 0, pageContentOwnsLayout: Bool = false, interactiveTitle: Bool = false,
                @ViewBuilder titleFace: () -> Title, @ViewBuilder medium: () -> Medium,
                @ViewBuilder expanded: () -> Expanded, @ViewBuilder content: () -> Content,
                @ViewBuilder pinned: () -> Pinned) {
        self._detent = detent
        self.lip = lip
        self.readout = readout
        self.pips = pips
        self.title = title
        self.pageScrollIdentifier = pageScrollIdentifier
        self.pageContentOwnsLayout = pageContentOwnsLayout
        self.recedeProgress = recedeProgress
        self.titleFace = titleFace()
        self.interactiveTitle = interactiveTitle
        self.trailingItems = trailingItems
        self.medium = medium()
        self.expanded = expanded()
        self.content = content()
        self.pinned = pinned()
    }

    private var hasExpanded: Bool { Expanded.self != EmptyView.self }
    private var activeLip: LipTone { readoutStatus?.lip ?? lip }
    private var drumWidth: CGFloat? { model.frame.drumWidth(trailingItems: trailingItems) }

    public var body: some View {
        GeometryReader { safeViewport in
            GeometryReader { viewport in
                let inferredSafeTop = max(0, viewport.size.height - safeViewport.size.height)
                let resolvedViewportMinY = viewportMinY ?? 0
                let resolvedSafeTop = safeMinY ?? (resolvedViewportMinY + inferredSafeTop)
                let frame = PublicHeadFrame(
                    viewport: CGRect(x: 0, y: resolvedViewportMinY,
                                     width: viewport.size.width, height: viewport.size.height),
                    safeTop: resolvedSafeTop,
                    bottomInset: viewport.safeAreaInsets.bottom, barBottom: model.barBottom
                )
                let clampedRecede = min(1, max(0, recedeProgress))
                let effectiveTop = clampedRecede > 0.001 ? (latchedTop ?? frame.top) : frame.top
                let recedeOffset = reduceMotion ? 0 : -(effectiveTop + PublicHeadGeometry.lipRow + 48) * clampedRecede
                page(reachFloor: frame.reachFloor)
                    .overlay {
                        PublicHeadScrim(model: model)
                            .gesture(drag)
                            .onTapGesture { move(to: .compact, velocity: 0, touched: true) }
                    }
                    .overlay(alignment: .top) {
                        drawer
                            .background(alignment: .top) {
                                PublicColor.ground.frame(height: PublicHeadGeometry.lipRow).allowsHitTesting(false)
                            }
                            .offset(y: recedeOffset)
                            .opacity(reduceMotion ? (1 - clampedRecede) : 1)
                            .allowsHitTesting(clampedRecede < 0.01)
                            .accessibilityHidden(clampedRecede >= 0.5)
                    }
                    .padding(.top, effectiveTop)
                    .background {
                        // Measure only global Y so horizontal Sidebar travel never invalidates PublicHead.
                        Color.clear
                            .allowsHitTesting(false)
                            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { minY in
                                if viewportMinY != minY { viewportMinY = minY }
                            }
                    }
                    .onChange(of: frame, initial: true) { _, frame in
                        if recedeProgress <= 0.001 {
                            latchedTop = frame.top
                            model.frame = frame
                        }
                    }
            }
            .ignoresSafeArea(.container, edges: .top)
        }
            .background {
                Color.clear
                    .allowsHitTesting(false)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { minY in
                        if safeMinY != minY { safeMinY = minY }
                    }
            }
            .preference(key: PublicHeadPreference.self, value: model)
            .onPreferenceChange(PublicHeadReadoutPreference.self) { readoutStatus = $0 }
            .onDisappear { model.landingTask?.cancel() }
            .background {
                PublicHeadGeometrySync(model: model)
                PublicHeadHaptics(model: model)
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
            #if DEBUG && os(iOS)
            .overlay(alignment: .bottom) { HeadTunerPanel() }
            #endif
            .toolbarTitleDisplayMode(.inline)
            #if os(iOS)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            #endif
            .toolbar {
                ToolbarItem(placement: .principal) {
                    if interactiveTitle {
                        titleFace
                            .frame(width: drumWidth, height: PublicHeadGeometry.strip)
                            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: {
                                model.barBottom = $0
                            }
                            .simultaneousGesture(drag)
                    } else {
                        PublicHeadDrum(model: model, width: drumWidth, readout: readout, pips: pips,
                                       readoutStatus: readoutStatus, title: title, titleFace: titleFace,
                                       reduceMotion: reduceMotion) {
                            move(to: model.detent == .compact ? .medium : .compact, velocity: 0, touched: true)
                        }
                        .highPriorityGesture(drag)
                    }
                }
                .sharedBackgroundVisibility(.hidden)
            }
    }

    @ViewBuilder private func page(reachFloor: CGFloat) -> some View {
        let scroll = ScrollView {
            Group {
                if pageContentOwnsLayout {
                    content
                } else {
                    LazyVStack(spacing: 0) { content }
                }
            }
            .modifier(PublicHeadTrack(model: model, part: .recede))
        }
        .scrollIndicators(.hidden)
        .pausesOLEDChromaWhileScrolling()
        .contentMargins(.top, PublicHeadGeometry.lipRow, for: .scrollContent)
        .scrollEdgeEffectHidden(true, for: .top)
        .modifier(PublicHeadPinned(pinned: Pinned.self == EmptyView.self ? nil : pinned))
        .modifier(PublicHeadPageIdentifier(identifier: pageScrollIdentifier))
        .background(PublicColor.ground)
        .modifier(PublicHeadTrack(model: model, part: .veil))
        #if os(iOS)
        scroll.gesture(PublicHeadReach(floor: reachFloor,
                                       isActive: { model.detent == .compact && model.held == nil },
                                       changed: dragChanged, ended: dragEnded))
        #else
        scroll
        #endif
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
            PublicHeadLip(model: model, tone: activeLip, name: title) { target in
                move(to: target, velocity: 0, touched: true)
            }
            .opacity(1 - min(1, max(0, recedeProgress)))
            .animation(PublicMotion.lipGlintFade, value: recedeProgress > 0.01)
            .modifier(PublicHeadTrack(model: model, part: .lip))
            .highPriorityGesture(drag)
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    /// Both instruments in one layer below the bar. The swap adds their light instead of stacking them, so whatever
    /// the two share holds still at full strength while only what differs dissolves.
    private var windows: some View {
        PublicHeadWindows(model: model, hasExpanded: hasExpanded, medium: medium, expanded: expanded,
                          drag: drag, expandedScroll: $expandedScroll)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { dragChanged($0.translation.height) }
            .onEnded { dragEnded($0.velocity.height) }
    }

    private func dragChanged(_ translation: CGFloat) {
        let start = model.dragStart ?? model.presented(at: .now)
        if model.dragStart == nil {
            model.dragStart = start
            model.flights = []
            model.landingTask?.cancel()
            model.landingTask = nil
        }
        model.hold(model.geometry.dragged(from: start, by: translation),
                   fromCompact: start <= PublicHeadGeometry.lipRow + 1, reduceMotion: reduceMotion)
    }

    private func dragEnded(_ velocity: CGFloat) {
        model.dragStart = nil
        release(velocity: velocity)
    }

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
        model.capped = target == .medium && presentedFrom < to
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
            model.scheduleLanding(after: delay, reduceMotion: reduceMotion)
        }
    }
}

/// Something that can cover a whole page, such as the open sidebar.
@MainActor
public protocol PublicHeadCover: AnyObject {
    var coversPage: Bool { get }
}

public extension EnvironmentValues {
    /// True while the surrounding Top Drawer window is open or being dragged so heavy instrument animations stay idle
    /// while tucked in compact state.
    @Entry var publicHeadDrawerOpen = false

    /// A head that arrives covered and closed builds its expanded instrument once the cover lifts, so that hidden work
    /// never holds up the cover's own motion. This is the cover itself and not a flag, since a flag that flips would
    /// send every view on the page an update just as the cover starts to move.
    @Entry var publicHeadCover: (any PublicHeadCover)?
}

private struct PublicHeadHaptics: View {
    let model: PublicHeadModel

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .sensoryFeedback(PublicHaptics.detent, trigger: model.landed)
            .sensoryFeedback(PublicHaptics.detentCrossed, trigger: model.crossed)
            .sensoryFeedback(PublicHaptics.drawerArmed, trigger: model.armed) { _, armed in armed }
    }
}

private struct PublicHeadGeometrySync: View {
    let model: PublicHeadModel

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: model.geometry, initial: true) { _, geometry in
                guard model.held == nil else { return }
                let depth = geometry.depth(model.detent)
                if model.depth != depth { model.depth = depth }
            }
    }
}

private struct PublicHeadWindows<Medium: View, Expanded: View, Drag: Gesture>: View {
    let model: PublicHeadModel
    let hasExpanded: Bool
    let medium: Medium
    let expanded: Expanded
    let drag: Drag
    @Binding var expandedScroll: ScrollPosition
    @Environment(\.publicHeadCover) private var cover

    var body: some View {
        let isDragging = model.isDragging
        let mediumOpen = model.detent == .medium || (model.detent == .expanded && !hasExpanded)
        let expandedOpen = model.detent == .expanded
        let stack = ZStack(alignment: .top) {
            medium
                .environment(\.publicHeadDrawerOpen, mediumOpen || isDragging)
                .padding(.bottom, PublicHeadGeometry.openLipGap)
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.mediumHeight = $0 }
                .modifier(PublicHeadTrack(model: model, part: .medium))
                .gesture(drag)
                .allowsHitTesting(mediumOpen)
                .accessibilityHidden(!mediumOpen)
            if hasExpanded, expandedOpen || model.expandedHeight > 0 || cover?.coversPage != true {
                let geometry = model.geometry
                let fits = model.expandedHeight <= geometry.expandedShown + 1
                ScrollView {
                    expanded
                        .environment(\.publicHeadDrawerOpen, expandedOpen || isDragging)
                        .padding(.bottom, PublicHeadGeometry.openLipGap)
                        .frame(maxWidth: .infinity)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.expandedHeight = $0 }
                }
                .scrollIndicators(.hidden)
                .pausesOLEDChromaWhileScrolling()
                // A root's `.scrollPosition` on the head reaches every scroll view under it. The instrument keeps its
                // own, so the page's restored band never scrolls it to its end or pins it against a drag.
                .scrollPosition($expandedScroll)
                .onScrollGeometryChange(for: CGFloat.self) {
                    PublicHeadGeometry.frostScrollRise(offset: $0.contentOffset.y, topInset: $0.contentInsets.top)
                } action: { _, rise in
                    model.scrollRise = rise
                }
                .scrollDisabled(fits)
                .scrollBounceBehavior(.basedOnSize)
                .scrollEdgeEffectHidden(true, for: .all)
                .scrollClipDisabled()
                .frame(height: geometry.expandedShown)
                .modifier(PublicHeadTrack(model: model, part: .expanded))
                .gesture(drag, isEnabled: fits)
                .allowsHitTesting(expandedOpen)
                .accessibilityHidden(!expandedOpen)
                .blendMode(.plusLighter)
            }
        }
        if hasExpanded {
            stack.compositingGroup()
        } else {
            stack
        }
    }
}

private struct PublicHeadFootShadow: View, Equatable {
    let surface: PublicSurface
    let height: CGFloat
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.surface == rhs.surface && lhs.height == rhs.height
    }

    var body: some View {
        GeometryReader { box in
            if box.size.width > 0 {
                let scale = displayScale
                let layer = PublicSlabBacking.RasterLayer.horizontalSlice(
                    surface: surface, size: CGSize(width: box.size.width, height: height),
                    radius: PublicRadius.head
                )
                if let image = PublicSurfaceRasterCache.shared.image(
                    for: layer.surface, size: layer.size, scale: scale,
                    colorScheme: colorScheme, contrast: colorSchemeContrast
                ) {
                    let margin = 2 * layer.surface.outset
                    Image(decorative: image, scale: scale)
                        .resizable(capInsets: layer.caps)
                        .frame(width: box.size.width + margin, height: height + margin)
                        .frame(width: box.size.width, height: height)
                } else {
                    surface.canvas.padding(-surface.outset)
                }
            }
        }
        .frame(height: height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private extension View {
    func headFade(_ gradient: LinearGradient, height: CGFloat) -> some View {
        self.mask(alignment: .top) { gradient.frame(height: height) }
    }
}

/// Render the inset shadows and their fade together once, at the same scale as the live drawer.
/// The moving foot only stretches the finished bitmap.
@MainActor
private final class PublicHeadFootBevelCache {
    static let shared = PublicHeadFootBevelCache()

    private struct Key: Hashable {
        let shape: PublicShape
        let shadows: [PublicShadow]
        let size: CGSize
        let scale: CGFloat
        let dark: Bool
        let increasedContrast: Bool
    }

    private var entries: [Key: CGImage] = [:]
    private var order: [Key] = []
    private static let limit = 8

    func image(for layer: PublicSlabBacking.RasterLayer, width: CGFloat, scale: CGFloat,
               colorScheme: ColorScheme, contrast: ColorSchemeContrast) -> CGImage? {
        let surface = layer.surface
        let size = CGSize(width: width, height: layer.size.height)
        let key = Key(shape: surface.shape, shadows: surface.shadows, size: size, scale: scale,
                      dark: colorScheme == .dark, increasedContrast: contrast == .increased)
        if let hit = entries[key] { return hit }
        // The corner coverage of the inset rings depends on the canvas width. Rasterize at the
        // drawer's width before removing the uniform middle columns.
        let fade = LinearGradient(colors: [PublicColor.black.opacity(0), PublicColor.black],
                                  startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.5))
        let renderer = ImageRenderer(content: surface.canvas
            .frame(width: size.width, height: size.height)
            .headFade(fade, height: size.height)
            .environment(\.colorScheme, colorScheme)
            .environment(\.displayScale, scale))
        renderer.scale = scale
        guard let image = renderer.cgImage,
              let baked = compact(image, to: layer, scale: scale) else { return nil }
        if entries.count >= Self.limit, let oldest = order.first {
            order.removeFirst()
            entries.removeValue(forKey: oldest)
        }
        entries[key] = baked
        order.append(key)
        return baked
    }

    private func compact(_ image: CGImage, to layer: PublicSlabBacking.RasterLayer, scale: CGFloat) -> CGImage? {
        guard layer.caps.trailing > 0 else { return image }
        let width = Int((layer.size.width * scale).rounded())
        let trailing = Int((layer.caps.trailing * scale).rounded())
        guard let space = image.colorSpace,
              let context = CGContext(data: nil, width: width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Keep the leading cap and stretch strip, then copy the trailing cap at its original pixel scale.
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setBlendMode(.copy)
        context.draw(image, in: bounds)
        context.clip(to: CGRect(x: width - trailing, y: 0, width: trailing, height: image.height))
        context.draw(image, in: bounds.offsetBy(dx: CGFloat(width - image.width), dy: 0))
        return context.makeImage()
    }
}

struct PublicHeadFootBevel: View, Equatable {
    let surface: PublicSurface
    let height: CGFloat
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.surface == rhs.surface && lhs.height == rhs.height
    }

    var body: some View {
        GeometryReader { box in
            if box.size.width > 0 {
                let scale = max(displayScale, 1)
                let layer = PublicSlabBacking.RasterLayer.horizontalSlice(
                    surface: surface, size: CGSize(width: box.size.width, height: height),
                    radius: PublicRadius.head
                )
                if let image = PublicHeadFootBevelCache.shared.image(
                    for: layer, width: box.size.width, scale: scale,
                    colorScheme: colorScheme, contrast: colorSchemeContrast
                ) {
                    Image(decorative: image, scale: scale)
                        .resizable(capInsets: layer.caps)
                        .frame(width: box.size.width, height: height)
                } else {
                    Canvas { context, size in
                        let rect = CGRect(origin: .zero, size: size).insetBy(dx: surface.outset, dy: surface.outset)
                        PublicDraw.surface(&context, in: rect, shape: surface.shape,
                                           paints: surface.paints, shadows: surface.shadows)
                        context.blendMode = .destinationIn
                        context.fill(
                            Path(CGRect(origin: .zero, size: size)),
                            with: .linearGradient(
                                Gradient(stops: [
                                    .init(color: .clear, location: 0),
                                    .init(color: .black, location: 0.5),
                                    .init(color: .black, location: 1),
                                ]),
                                startPoint: .zero,
                                endPoint: CGPoint(x: 0, y: size.height)
                            )
                        )
                    }
                    .frame(width: box.size.width, height: height)
                }
            }
        }
        .frame(height: height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PublicHeadPageIdentifier: ViewModifier {
    let identifier: String?

    func body(content: Content) -> some View {
        if let identifier {
            #if DEBUG
            if StationPerf.isEnabled {
                content.modifier(PublicHeadScrollOffset()).accessibilityIdentifier(identifier)
            } else {
                content.accessibilityIdentifier(identifier)
            }
            #else
            content.accessibilityIdentifier(identifier)
            #endif
        } else {
            content
        }
    }
}

#if DEBUG
private struct PublicHeadScrollOffset: ViewModifier {
    @State private var offset = 0

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Int.self) { geometry in
                Int((geometry.contentOffset.y + geometry.contentInsets.top) / 32) * 32
            } action: { _, newValue in
                offset = newValue
            }
            .accessibilityValue(String(offset))
    }
}
#endif

public extension PublicHead where Pinned == EmptyView {
    init(detent: Binding<HeadDetent>, lip: LipTone, readout: String, pips: PublicReadoutPips? = nil,
         title: String, trailingItems: Int = 1, pageScrollIdentifier: String? = nil,
         recedeProgress: CGFloat = 0, pageContentOwnsLayout: Bool = false,
         @ViewBuilder titleFace: () -> Title, @ViewBuilder medium: () -> Medium,
         @ViewBuilder expanded: () -> Expanded, @ViewBuilder content: () -> Content) {
        self.init(detent: detent, lip: lip, readout: readout, pips: pips, title: title, trailingItems: trailingItems,
                  pageScrollIdentifier: pageScrollIdentifier, recedeProgress: recedeProgress,
                  pageContentOwnsLayout: pageContentOwnsLayout, titleFace: titleFace, medium: medium,
                  expanded: expanded, content: content, pinned: { EmptyView() })
    }
}

/// The pinned accessory rides in the scroll view's top safe area, drawn below the lip row, so the content margin
/// under the lip stays where it is.
private struct PublicHeadPinned<Pinned: View>: ViewModifier {
    let pinned: Pinned?

    func body(content: Content) -> some View {
        if let pinned {
            content.safeAreaInset(edge: .top, spacing: 0) {
                pinned.offset(y: PublicHeadGeometry.lipRow)
            }
        } else {
            content
        }
    }
}

public extension PublicHead where Expanded == EmptyView, Pinned == EmptyView {
    init(detent: Binding<HeadDetent>, lip: LipTone, readout: String, pips: PublicReadoutPips? = nil,
         title: String, trailingItems: Int = 1, @ViewBuilder titleFace: () -> Title, @ViewBuilder medium: () -> Medium,
         @ViewBuilder content: () -> Content) {
        self.init(detent: detent, lip: lip, readout: readout, pips: pips, title: title, trailingItems: trailingItems,
                  titleFace: titleFace, medium: medium, expanded: { EmptyView() }, content: content)
    }
}

nonisolated struct PublicHeadFrame: Hashable, Sendable {
    let viewport: CGRect
    let safeTop: CGFloat
    let bottomInset: CGFloat
    let barBottom: CGFloat?

    init(viewport: CGRect, safeTop: CGFloat, bottomInset: CGFloat, barBottom: CGFloat?) {
        // Horizontal page travel never changes the drawer's anchors.
        self.viewport = CGRect(x: 0, y: viewport.minY, width: viewport.width, height: viewport.height)
        self.safeTop = safeTop
        self.bottomInset = bottomInset
        self.barBottom = barBottom
    }

    var origin: CGFloat {
        let strip = PublicHeadGeometry.strip
        let lower = max(min(safeTop, viewport.minY + strip), safeTop - strip)
        let upper = min(viewport.maxY, safeTop + strip)
        guard let barBottom, barBottom > max(0, viewport.minY),
              barBottom >= lower, barBottom <= upper else { return safeTop }
        return barBottom
    }

    /// The bar's width between its keys. Nil until the viewport is measured, so the drum enters the bar at its own size:
    /// a bar item laid out at zero width shows nothing at all.
    func drumWidth(trailingItems: Int) -> CGFloat? {
        let key = PublicMetric.tap + 12
        let width = viewport.width - PublicMetric.gutter * 2 - key * 2 * CGFloat(max(1, trailingItems))
        return width > 0 ? width : nil
    }

    var top: CGFloat { origin - viewport.minY }
    var height: CGFloat { viewport.height + bottomInset }
    var reachFloor: CGFloat { origin + PublicHeadGeometry.lipRow + HeadTune.live.reach }
}

struct PublicHeadSlide: ViewModifier, Animatable {
    enum Part: Hashable {
        case surface, stretch, medium, expanded, lip, veil, recede, scrim, lampOpen
        case bottomBar(height: CGFloat)
    }

    var depth: CGFloat
    let stillDepth: CGFloat?
    let geometry: PublicHeadGeometry
    let part: Part
    var ceiling: CGFloat = .infinity
    var scrollModel: PublicHeadModel?

    nonisolated var animatableData: CGFloat {
        get { depth }
        set { depth = newValue }
    }

    func body(content: Content) -> some View {
        let place = stillDepth ?? depth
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
            veiled(content, at: level)
        case let .bottomBar(height):
            if progress > 0.99, height > 0 {
                // A native Menu can stay in the accessibility tree at zero opacity. Keep just its inset. The spring
                // dips just under 1 as it settles, so the cut sits below that or the bar is rebuilt unseen.
                Color.clear.frame(height: height).allowsHitTesting(false)
            } else {
                veiled(content, at: stillDepth == nil ? level : 0)
                    .opacity(1 - progress)
                    .transition(.identity)
            }
        case .recede:
            let scale = geometry.recedeScale(at: level, amount: HeadTune.live.recede)
            // Keep the page's identity across detents. The identity effect registers no scroll geometry reads.
            content.visualEffect { content, proxy in
                let anchor = Self.recedeAnchor(scale: scale) {
                    let height = proxy.size.height
                    let bottom = proxy.bounds(of: .scrollView(axis: .vertical))?.maxY ?? height
                    return bottom / max(1, height)
                }
                return content.scaleEffect(scale, anchor: anchor)
            }
        case .scrim: content.opacity(geometry.scrimOpacity(level))
        case .lampOpen: content.opacity(progress)
        }
    }

    private func veiled(_ content: Content, at level: CGFloat) -> some View {
        content.blur(radius: geometry.veilBlur(level))
    }

    nonisolated static func recedeAnchor(scale: CGFloat, viewportBottom: () -> CGFloat) -> UnitPoint {
        guard scale != 1 else { return .center }
        return UnitPoint(x: 0.5, y: viewportBottom())
    }

    /// Only the open part takes touches, so a tap below the foot reaches the scrim.
    private func window(_ content: Content, at depth: CGFloat, emerging: Bool) -> some View {
        let tallest = geometry.tallest, open = geometry.window(depth), slide = geometry.slide(depth)
        let length = emerging ? geometry.mediumHeight : geometry.expandedHeight
        let foot = min(HeadTune.live.footFeather, max(0, slide + length - open))
        return content
            .offset(y: slide)
            .frame(height: tallest, alignment: .top)
            .modifier(HeadWindowMask(depth: depth, geometry: geometry, foot: foot, scrollModel: scrollModel))
            .contentShape(HeadOpening(height: open))
    }
}

nonisolated private struct HeadOpening: Shape {
    var height: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: min(rect.height, max(0, height))))
    }
}

/// Fade the instrument into the drawer's own anodized slab, including its gradient and lamp light.
private struct HeadWindowMask: ViewModifier {
    let depth: CGFloat
    let geometry: PublicHeadGeometry
    let foot: CGFloat
    let scrollModel: PublicHeadModel?

    func body(content: Content) -> some View {
        let open = geometry.window(depth)
        let frost = geometry.frost(at: depth, scrollRise: scrollModel?.scrollRise ?? 0)
        let gradient = LinearGradient(stops: frost.maskStops(open: open, foot: foot), startPoint: .top, endPoint: .bottom)
        content.headFade(gradient, height: open)
    }
}

/// The bar lives outside the drawer's scroll view. Pass its model up once so only the bar tracks the drag.
public struct PublicHeadBottomBar<Bar: View>: ViewModifier {
    @State private var model: PublicHeadModel?
    @State private var height: CGFloat = 0
    private let bar: Bar
    private let onOpen: () -> Void

    public init(onOpen: @escaping () -> Void, @ViewBuilder bar: () -> Bar) {
        self.onOpen = onOpen
        self.bar = bar()
    }

    public func body(content: Content) -> some View {
        content
            .onPreferenceChange(PublicHeadPreference.self) { model = $0 }
            .safeAreaBar(edge: .bottom) {
                if let model {
                    let open = model.detent != .compact
                    bar
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                        .modifier(PublicHeadTrack(model: model, part: .bottomBar(height: height)))
                        .allowsHitTesting(!open)
                        .accessibilityHidden(open)
                        .onChange(of: open, initial: true) { _, open in
                            if open { onOpen() }
                        }
                } else {
                    bar
                }
            }
    }
}

struct PublicHeadTrack: ViewModifier {
    let model: PublicHeadModel
    let part: PublicHeadSlide.Part
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.modifier(PublicHeadSlide(depth: model.shown, stillDepth: reduceMotion ? model.shown : nil,
                                         geometry: model.geometry, part: part,
                                         ceiling: model.capped ? model.geometry.depth(.medium) : .infinity,
                                         scrollModel: part == .expanded ? model : nil))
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
            if let color = lip.spillColor {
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
            PublicHeadFootShadow(surface: Self.footShadow, height: Self.foot).equatable()
            Self.shape.fill(Self.paint)
            PublicHeadFootBevel(surface: Self.footBevel, height: Self.foot).equatable()
            if let color = lip.spillColor {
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
            PublicHeadActiveSpill(model: model, geometry: geometry, color: color)
            if !reduceMotion {
                PublicHeadArmedSpill(model: model, color: color)
                PublicHeadGlintSpill(model: model, color: color)
            }
        }
    }
}

private struct PublicHeadActiveSpill: View {
    let model: PublicHeadModel
    let geometry: PublicHeadGeometry
    let color: Color

    var body: some View {
        PublicHeadLampSpill(depth: model.shown, geometry: geometry, color: color)
    }
}

private struct PublicHeadArmedSpill: View {
    let model: PublicHeadModel
    let color: Color

    var body: some View {
        PublicHeadSpillGradient(spill: .armed, color: color).equatable()
            .opacity(model.armed ? 1 : 0)
            .animation(HeadTune.timed(PublicMotion.light), value: model.armed)
    }
}

private struct PublicHeadGlintSpill: View {
    let model: PublicHeadModel
    let color: Color

    var body: some View {
        PublicHeadSpillGradient(spill: .glint, color: color).equatable()
            .modifier(HeadFlash(trigger: model.flashes))
    }
}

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

/// One lamp for the life of the head, with lit layers fading over it, so a state change never replaces the lamp.
struct PublicHeadSteadyLamp: View {
    let model: PublicHeadModel
    let tone: LipTone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            tone.lamp(for: .rest, reduceMotion: reduceMotion).sized(LipLamp.lamp)
            tone.lamp(for: .open, reduceMotion: reduceMotion).sized(LipLamp.lamp)
                .modifier(PublicHeadTrack(model: model, part: .lampOpen))
            if !reduceMotion {
                tone.lamp(for: .armed, reduceMotion: false).sized(LipLamp.lamp)
                    .opacity(model.armed ? 1 : 0)
                    .animation(HeadTune.timed(PublicMotion.light), value: model.armed)
                tone.lamp(for: .glint, reduceMotion: false).sized(LipLamp.lamp)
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

    nonisolated var animatableData: CGFloat {
        get { depth }
        set { depth = newValue }
    }

    var body: some View {
        PublicHeadSpillGradient(spill: geometry.lampSpill(depth), color: color).equatable()
    }
}

private struct PublicHeadSpillGradient: View, Equatable {
    let spill: PublicLampSpill
    let color: Color

    var body: some View {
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
            .modifier(PublicHeadTrack(model: model, part: .scrim))
            .contentShape(Rectangle())
            .ignoresSafeArea()
            .allowsHitTesting(model.detent != .compact)
            .accessibilityHidden(true)
    }
}

struct PublicHeadDrum<Title: View>: View {
    let model: PublicHeadModel
    let width: CGFloat?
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
                    .frame(height: 38)
                    .modifier(PublicHeadDrumFace(turn: turn, face: .title, still: reduceMotion))
            }
            .frame(width: width, height: PublicHeadGeometry.strip)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { model.barBottom = $0 }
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
        .accessibilityAddTraits([.isHeader, .isButton])
        .accessibilityAction(.default, toggle)
        .accessibilityIdentifier("publicHead.drum")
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
        let opacity = Self.opacity(of: face, turn: turn)
        content
            .blur(radius: opacity > 0 ? Self.blur * pow(sin(radians), 2) : 0)
            .opacity(opacity)
            .modifier(PublicHeadDrumProjection(radians: radians, depth: PublicHeadGeometry.strip / 2))
    }

    /// One face is gone before the other appears, so the readout and the wordmark never show through each other.
    static func opacity(of face: Face, turn: Double) -> Double {
        max(0, cos((face == .readout ? turn : 1 - turn) * .pi))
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

/// The lip reaches past its own row on every side except up into an open window: a row the window draws down to the
/// lip takes its taps there, and the lip keeps its own row and the reach below it.
nonisolated struct LipTarget: Shape {
    static let reach: CGFloat = 8
    var open: Bool

    func path(in rect: CGRect) -> Path {
        let up = open ? 0 : Self.reach
        return Path(CGRect(x: rect.minX - Self.reach, y: rect.minY - up,
                           width: rect.width + 2 * Self.reach, height: rect.height + Self.reach + up))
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
                .contentShape(LipTarget(open: model.detent != .compact))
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
