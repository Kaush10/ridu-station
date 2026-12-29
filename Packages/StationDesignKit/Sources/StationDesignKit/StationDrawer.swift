import SwiftUI
#if os(iOS)
import UIKit
#endif

nonisolated public enum StationDrawerKind: Hashable, Sendable {
    case heroPeek
    /// A hero peek whose page art overhangs the sheet at the half and docks into the card on the way to `.large`.
    case overhang
    case fitted
    case workspace

    public static let heroPeekBottomPadding: CGFloat = 18
    public static let minimumHeroPeekHeight: CGFloat = 220
    public static let minimumFittedHeight: CGFloat = 160
    /// The tallest a hero peek's card may stand, as a share of the screen, safe area included.
    public static let heroPeekScreenCap: CGFloat = 0.62

    public func detents(accessibility: Bool, measured: CGFloat? = nil, bottomSafeArea: CGFloat = 0,
                        screenHeight: CGFloat? = nil) -> Set<PresentationDetent> {
        presentation(accessibility: accessibility, measured: measured, bottomSafeArea: bottomSafeArea,
                     screenHeight: screenHeight).stops
    }

    public func preferredDetent(accessibility: Bool, measured: CGFloat? = nil, prefersFull: Bool = false,
                                bottomSafeArea: CGFloat = 0, screenHeight: CGFloat? = nil) -> PresentationDetent {
        presentation(accessibility: accessibility, measured: measured, bottomSafeArea: bottomSafeArea,
                     screenHeight: screenHeight).selection(prefersFull: prefersFull)
    }

    nonisolated struct Presentation {
        let stops: Set<PresentationDetent>
        let primary: PresentationDetent

        func selection(prefersFull: Bool) -> PresentationDetent {
            prefersFull && stops.contains(.large) ? .large : primary
        }

        func selectionBinding(_ selectedLarge: Binding<Bool>) -> Binding<PresentationDetent> {
            Binding(get: { selection(prefersFull: selectedLarge.wrappedValue) }, set: { stop, transaction in
                // Only a two-stop hero drawer can change the user's full-height choice.
                guard primary != .large, stops.contains(.large), stops.contains(stop) else { return }
                selectedLarge.transaction(transaction).wrappedValue = stop == .large
            })
        }
    }

    func presentation(accessibility: Bool, measured: CGFloat? = nil, bottomSafeArea: CGFloat = 0,
                      screenHeight: CGFloat? = nil, previousFit: PresentationDetent? = nil) -> Presentation {
        if accessibility || self == .workspace { return Presentation(stops: [.large], primary: .large) }
        let height = normalizedHeight(measured, bottomSafeArea: bottomSafeArea, screenHeight: screenHeight)
        let compact = height.map { PresentationDetent.height($0) } ?? .medium
        var stops: Set<PresentationDetent> = [compact]
        if self != .fitted {
            stops.insert(.large)
        } else if let previousFit, previousFit != .large {
            stops.insert(previousFit)
        }
        return Presentation(stops: stops, primary: compact)
    }

    /// Solid on the large stop, at accessibility sizes and in a workspace; glass at the half and between stops.
    /// `onLarge` is `StationOverhang.onLarge`, which changes when the sheet lands, not when a stop is selected.
    public func surface(onLarge: Bool, accessibility: Bool) -> StationSheetSurface {
        accessibility || self == .workspace || onLarge ? .solid : .glass
    }

    public func acceptsMeasurement(at detent: PresentationDetent, accessibility: Bool) -> Bool {
        guard !accessibility else { return false }
        switch self {
        case .heroPeek, .overhang: return detent != .large
        case .fitted: return true
        case .workspace: return false
        }
    }

    /// A hero peek fits its hero, capped so the card stays within `heroPeekScreenCap` of a known screen height.
    public func normalizedHeight(_ measured: CGFloat?, bottomSafeArea: CGFloat = 0,
                                 screenHeight: CGFloat? = nil) -> CGFloat? {
        guard let measured, measured.isFinite, measured > 0 else { return nil }
        let safeArea = max(0, bottomSafeArea.isFinite ? bottomSafeArea : 0)
        switch self {
        case .heroPeek, .overhang:
            let fitted = max(Self.minimumHeroPeekHeight, (measured + Self.heroPeekBottomPadding - safeArea).rounded(.up))
            guard let screenHeight, screenHeight.isFinite, screenHeight > 0 else { return fitted }
            let cap = (Self.heroPeekScreenCap * screenHeight).rounded() - safeArea
            return cap > 0 ? min(fitted, cap) : nil
        case .fitted:
            return max(Self.minimumFittedHeight, (measured - safeArea).rounded(.up))
        case .workspace:
            return nil
        }
    }

    static func roundedMeasurement(_ value: CGFloat) -> Int? {
        guard value.isFinite else { return nil }
        return Int(exactly: value.rounded(.up))
    }
}

nonisolated public enum StationDrawerLayout: Hashable, Sendable {
    case scroll
    case scrollFilling
    case plain
}

public enum StationDrawerFooterStyle {
    case bar
    case inset
}

nonisolated private enum StationDrawerSpace {
    static let content = "StationDrawer.content"
}

private final class StationHeroReporter: Equatable {
    var onReport: ((CGFloat) -> Void)?

    nonisolated static func == (lhs: StationHeroReporter, rhs: StationHeroReporter) -> Bool {
        lhs === rhs
    }

    func report(_ bottom: CGFloat) {
        onReport?(bottom)
    }
}

extension EnvironmentValues {
    @Entry fileprivate var stationHeroReporter: StationHeroReporter? = nil
    /// The surface a drawer's hero takes its inset from. It follows landings only; nil outside a drawer.
    @Entry fileprivate var stationHeroSurface: StationSheetSurface? = nil
    /// How far an overhang drawer's art has docked into its card, from 0 at the half to 1 at `.large`.
    /// 1 in every other drawer.
    @Entry public var stationDock: CGFloat = 1
    /// True once a hero peek or overhang drawer has settled on `.large`, until it settles back on its half. Always true
    /// in a workspace drawer, and in a fitted one only at accessibility sizes. It never changes mid-drag.
    @Entry public var stationDrawerLandedLarge: Bool = false
    @Entry fileprivate var gameDrawerTint: Color?
}

public extension View {
    func gameDrawer(tint: Color = PublicColor.figureDim) -> some View {
        environment(\.gameDrawerTint, tint)
    }

    func stationHero() -> some View {
        modifier(StationHeroMarker())
    }
}

private struct StationHeroMarker: ViewModifier {
    @Environment(\.stationHeroReporter) private var reporter
    @Environment(\.stationHeroSurface) private var heroSurface
    @Environment(\.stationSheetSurface) private var sheetSurface

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Int?.self) { proxy in
                StationDrawerKind.roundedMeasurement(proxy.frame(in: .named(StationDrawerSpace.content)).maxY)
            } action: { bottom in
                guard let bottom, bottom > 0 else { return }
                reporter?.report(CGFloat(bottom))
            }
            .padding(.bottom, (heroSurface ?? sheetSurface) == .glass ? StationDrawerKind.heroPeekBottomPadding : 0)
    }
}

public struct StationDrawer<Content: View, Footer: View>: View {
    private let kind: StationDrawerKind
    private let layout: StationDrawerLayout
    private let spacing: CGFloat
    private let prefersFull: Bool
    private let dismissDisabled: Bool
    private let fittedHeightCap: CGFloat?
    private let animatesFit: Bool
    private let overhang: Binding<StationOverhang>?
    private let content: Content
    private let footerStyle: StationDrawerFooterStyle
    private let footer: Footer

    // Keep the user's choice as the measured stop moves or accessibility temporarily forces .large.
    @State private var selectedLarge: Bool
    @State private var measuredHeight: CGFloat?
    @State private var previousFit: PresentationDetent?
    @State private var viewport: CGFloat = 0
    @State private var footerHeight: CGFloat = 0
    @State private var bottomSafeArea: CGFloat = 0
    private final class TrackBox {
        var value: StationOverhang
        init(_ value: StationOverhang) { self.value = value }
    }

    @State private var heroReporter = StationHeroReporter()
    @State private var trackBox: TrackBox
    @State private var appearance: Appearance
    @State private var dock: CGFloat
    @State private var settleTicket: UInt = 0
    @State private var screenHeight: CGFloat?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dismiss) private var dismiss

    /// Pass a stable hero height (including the top gutter) for paged content whose rows vary between pages.
    /// `overhang` receives where a hero peek or overhang drawer sits, for art the presenting page draws over it.
    public init(_ kind: StationDrawerKind, layout: StationDrawerLayout = .scroll, spacing: CGFloat = 16,
                prefersFull: Bool = false, dismissDisabled: Bool = false, fittedHeightCap: CGFloat? = nil,
                animatesFit: Bool = false, heroHeight: CGFloat? = nil, overhang: Binding<StationOverhang>? = nil,
                footerStyle: StationDrawerFooterStyle = .bar,
                @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.kind = kind
        self.layout = layout
        self.spacing = spacing
        self.prefersFull = prefersFull
        self.dismissDisabled = dismissDisabled
        self.fittedHeightCap = fittedHeightCap
        self.animatesFit = animatesFit
        self.overhang = overhang
        self.content = content()
        self.footerStyle = footerStyle
        self.footer = footer()
        let height = kind == .heroPeek || kind == .overhang ? heroHeight : nil
        self._measuredHeight = State(initialValue: height)
        let detent = kind.preferredDetent(accessibility: false, measured: height, prefersFull: prefersFull)
        self._selectedLarge = State(initialValue: prefersFull)
        let track = StationOverhang(presenting: detent == .large ? .large : .half)
        self._trackBox = State(initialValue: TrackBox(track))
        self._appearance = State(initialValue: Appearance(track))
        self._dock = State(initialValue: track.dock)
    }


    private var accessibility: Bool { typeSize.isAccessibilitySize && (kind != .fitted || fittedHeightCap == nil) }

    private var effectiveMeasured: CGFloat? {
        guard let measuredHeight else { return nil }
        guard kind == .fitted else { return measuredHeight }
        let height = measuredHeight + footerHeight
        return fittedHeightCap.map { min($0, height) } ?? height
    }

    /// The ground: glass from the moment a drag leaves the large stop, solid again once the sheet lands back on it.
    private var activeSurface: StationSheetSurface {
        reduceTransparency ? .solid : kind.surface(onLarge: tracksFrame && appearance.restsOnLarge, accessibility: accessibility)
    }

    /// The hero's inset changes only when the sheet lands, so a drag never moves the content under the finger.
    private var heroSurface: StationSheetSurface {
        reduceTransparency ? .solid : kind.surface(onLarge: tracksFrame && appearance.onLarge, accessibility: accessibility)
    }

    private var presentation: StationDrawerKind.Presentation {
        kind.presentation(accessibility: accessibility, measured: effectiveMeasured, bottomSafeArea: bottomSafeArea,
                          screenHeight: screenHeight, previousFit: previousFit)
    }

    private var tracksFrame: Bool { kind == .heroPeek || kind == .overhang }

    private var halfHeight: CGFloat? {
        kind.normalizedHeight(effectiveMeasured, bottomSafeArea: bottomSafeArea, screenHeight: screenHeight)
    }

    private var landedLarge: Bool {
        switch kind {
        case .heroPeek, .overhang: appearance.landed == .large
        case .fitted: accessibility
        case .workspace: true
        }
    }

    public var body: some View {
        let _ = (heroReporter.onReport = reportHeroBottom)
        let sheet = presentation
        let regularDetents = sheet.stops
        let detent = sheet.selection(prefersFull: selectedLarge)
        let backgroundInteraction: PresentationBackgroundInteraction = kind == .overhang && !accessibility
            ? .enabled(upThrough: sheet.primary) : .automatic
        drawerContent
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom.rounded() } action: { inset in
                // A fitted detent already sits above the keyboard. Subtract only the window inset.
                let bottom = kind == .fitted ? StationWindowMetrics.current()?.bottomInset : nil
                applyBottomSafeArea(max(0, min(inset, bottom ?? inset)))
            }
            .stationSheetGround(activeSurface)
            #if os(iOS)
            .gesture(DrawerRelease(atLowestStop: regularDetents.count == 1 || detent != .large) {
                if !dismissDisabled { dismiss() }
            })
            #endif
            .interactiveDismissDisabled(dismissDisabled)
            .presentationContentInteraction(.resizes)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { reportFrame($0) }
            .environment(\.stationHeroReporter, heroReporter)
            .environment(\.stationHeroSurface, heroSurface)
            .environment(\.stationDock, kind == .overhang ? dock : 1)
            .environment(\.stationDrawerLandedLarge, landedLarge)
            .preferredColorScheme(.dark)
            .presentationDetents(regularDetents, selection: sheet.selectionBinding($selectedLarge))
            .presentationDragIndicator(.visible)
            .presentationBackgroundInteraction(backgroundInteraction)
            .onAppear {
                let window = StationWindowMetrics.current()
                screenHeight = window?.height
                var next = trackBox.value
                next.largeEstimate = window?.largeHeight
                if tracksFrame && accessibility { next.select(.large) }
                publish(next)
                if prefersFull { selectedLarge = true }
            }
            .onChange(of: prefersFull) { _, full in
                selectedLarge = full
            }
            .onChange(of: detent) { _, selected in
                guard tracksFrame else { return }
                var next = trackBox.value
                next.select(selected == .large ? .large : .half)
                publish(next)
            }
            .onDisappear {
                overhang?.wrappedValue = StationOverhang()
            }
            #if DEBUG
            .modifier(StationDrawerTrace(selectedLarge: detent == .large, landed: appearance.landed, surface: activeSurface))
            #endif
    }

    private var bottomPadding: CGFloat {
        if Footer.self != EmptyView.self { return 16 }
        if kind == .fitted && !accessibility { return StationDrawerKind.heroPeekBottomPadding }
        return max(0, 22 - bottomSafeArea)
    }

    @ViewBuilder
    private var drawerContent: some View {
        let fillHeight = layout == .scrollFilling && landedLarge && viewport > 0 ? viewport : nil
        let bodyView = Group {
            switch layout {
            case .scroll, .scrollFilling:
                ScrollView {
                    VStack(alignment: .leading, spacing: spacing) {
                        content
                    }
                    .padding(EdgeInsets(top: 22, leading: PublicMetric.gutter,
                                        bottom: bottomPadding,
                                        trailing: PublicMetric.gutter))
                    .frame(maxWidth: .infinity, minHeight: fillHeight, idealHeight: fillHeight,
                           alignment: .topLeading)
                    .coordinateSpace(name: StationDrawerSpace.content)
                    .onGeometryChange(for: Int?.self) { proxy in
                        StationDrawerKind.roundedMeasurement(proxy.size.height)
                    } action: { height in
                        guard kind == .fitted, let height, height > 0 else { return }
                        applyMeasurement(CGFloat(height))
                    }
                }
                .scrollIndicators(.hidden)
                .pausesOLEDChromaWhileScrolling()
                .scrollBounceBehavior(.basedOnSize)
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    layout == .scrollFilling ? geometry.containerSize.height : 0
                } action: { _, height in
                    viewport = height
                }
                .ignoresSafeArea(.container, edges: kind == .fitted && !accessibility ? .bottom : [])
            case .plain:
                if tracksFrame {
                    GeometryReader { _ in content }
                        .coordinateSpace(name: StationDrawerSpace.content)
                } else {
                    content
                }
            }
        }

        if Footer.self == EmptyView.self {
            bodyView
        } else if tracksFrame && footerStyle == .inset {
            bodyView.safeAreaInset(edge: .bottom, spacing: 0) { footer }
        } else {
            bodyView
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    footer
                        .onGeometryChange(for: Int?.self) { proxy in
                            StationDrawerKind.roundedMeasurement(proxy.size.height)
                        } action: { height in
                            guard let height else { return }
                            let value = CGFloat(max(0, height))
                            if value != footerHeight { footerHeight = value }
                        }
                }
        }
    }

    private func reportHeroBottom(_ bottom: CGFloat) {
        guard tracksFrame else { return }
        applyMeasurement(bottom)
    }

    private func reportFrame(_ frame: CGRect) {
        guard tracksFrame else { return }
        var next = trackBox.value
        next.halfHeight = halfHeight
        guard next.report(frame) else {
            publish(next)
            return
        }
        withAnimation(PublicMotion.land, completionCriteria: .logicallyComplete) {
            settleTicket &+= 1
            publish(next)
        } completion: {
            var settled = trackBox.value
            settled.halfHeight = halfHeight
            settled.completeSettle()
            if settled != trackBox.value { publish(settled) }
        }
    }

    // Hero drawers need the surface and landing changes, while only overhang art follows every frame.
    private struct Appearance: Equatable {
        let restsOnLarge: Bool
        let onLarge: Bool
        let landed: StationOverhang.Stop?

        init(_ track: StationOverhang) {
            restsOnLarge = track.restsOnLarge
            onLarge = track.onLarge
            landed = track.landed
        }
    }

    private func publish(_ next: StationOverhang) {
        trackBox.value = next
        let nextAppearance = Appearance(next)
        if appearance != nextAppearance { appearance = nextAppearance }
        if kind == .overhang {
            let nextDock = next.dock
            if dock != nextDock { dock = nextDock }
        }
        overhang?.wrappedValue = next
    }

    private func applyMeasurement(_ raw: CGFloat) {
        let detent = presentation.selection(prefersFull: selectedLarge)
        guard kind.acceptsMeasurement(at: detent, accessibility: accessibility) else { return }
        guard abs((measuredHeight ?? 0) - raw) >= 1 else { return }
        // The system can animate between two heights only while both are valid stops.
        if animatesFit, kind == .fitted, measuredHeight != nil, !reduceMotion, !prefersFull {
            let from = detent
            previousFit = from
            withAnimation(PublicMotion.reveal, completionCriteria: .removed) {
                measuredHeight = raw
            } completion: {
                if previousFit == from { previousFit = nil }
            }
        } else {
            measuredHeight = raw
        }
    }

    private func applyBottomSafeArea(_ inset: CGFloat) {
        guard abs(bottomSafeArea - inset) >= 1 else { return }
        bottomSafeArea = inset
    }
}

/// `largeHeight` is the height a `.large` sheet gets: the window less its top and bottom safe areas.
private struct StationWindowMetrics {
    let height: CGFloat
    let largeHeight: CGFloat
    let bottomInset: CGFloat

    static func current() -> Self? {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.lazy.compactMap(\.keyWindow).first ?? scenes.first?.windows.first,
              window.bounds.height > 0 else { return nil }
        let insets = window.safeAreaInsets
        return Self(height: window.bounds.height, largeHeight: window.bounds.height - insets.top - insets.bottom,
                    bottomInset: insets.bottom)
        #else
        return nil
        #endif
    }
}

public extension StationDrawer where Footer == EmptyView {
    init(_ kind: StationDrawerKind, layout: StationDrawerLayout = .scroll, spacing: CGFloat = 16,
         prefersFull: Bool = false, dismissDisabled: Bool = false, fittedHeightCap: CGFloat? = nil,
         animatesFit: Bool = false, heroHeight: CGFloat? = nil, overhang: Binding<StationOverhang>? = nil,
         @ViewBuilder content: () -> Content) {
        self.init(kind, layout: layout, spacing: spacing, prefersFull: prefersFull, dismissDisabled: dismissDisabled,
                  fittedHeightCap: fittedHeightCap, animatesFit: animatesFit, heroHeight: heroHeight, overhang: overhang,
                  content: content, footer: { EmptyView() })
    }
}

public extension View {
    @ViewBuilder
    func stationInteractiveGlass(in shape: some Shape) -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            glassEffect(.station.interactive(), in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
        }
        #else
        background(.ultraThinMaterial, in: shape)
        #endif
    }
}

public struct StationDrawerHeader<Trailing: View>: View {
    private let title: String
    private let subtitle: String?
    private let trailing: Trailing

    public init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .publicText(PublicTextStyle(26, .bold, tracking: -0.02))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .publicText(PublicType.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
    }
}

public extension StationDrawerHeader where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil) {
        self.init(title, subtitle: subtitle, trailing: { EmptyView() })
    }
}

extension View {
    func stationSheetGround(_ surface: StationSheetSurface) -> some View {
        modifier(StationSheetGround(surface: surface))
    }
}

struct GameDrawerGround: View, Equatable {
    let tint: Color
    @Environment(\.displayScale) private var displayScale

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.tint == rhs.tint
    }

    @MainActor private static var tileCache: [CGFloat: CGImage] = [:]

    @MainActor static func scanlineTile(scale: CGFloat) -> CGImage? {
        let safeScale = scale.isFinite && scale > 0 ? scale : 1
        if let cached = tileCache[safeScale] { return cached }
        let tileSize = CGSize(width: 64, height: 32)
        let tile = Canvas { context, size in
            var lines = Path()
            for y in stride(from: 0.0, to: size.height, by: 2) {
                lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.5))
            }
            context.fill(lines, with: .color(PublicColor.white.opacity(0.024)))
        }
        .frame(width: tileSize.width, height: tileSize.height)
        let renderer = ImageRenderer(content: tile)
        renderer.scale = safeScale
        guard let image = renderer.cgImage else { return nil }
        if tileCache.count >= 4 { tileCache.removeAll(keepingCapacity: true) }
        tileCache[safeScale] = image
        return image
    }

    var body: some View {
        RadialGradient(colors: [tint.opacity(0.055), .clear], center: .topTrailing,
                       startRadius: 0, endRadius: 390)
            .overlay {
                if let tile = Self.scanlineTile(scale: displayScale) {
                    Image(decorative: tile, scale: displayScale)
                        .resizable(resizingMode: .tile)
                } else {
                    Canvas { context, size in
                        var lines = Path()
                        for y in stride(from: 0.0, to: size.height, by: 2) {
                            lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.5))
                        }
                        context.fill(lines, with: .color(PublicColor.white.opacity(0.024)))
                    }
                }
            }
            .allowsHitTesting(false)
    }
}

private struct StationSheetGround: ViewModifier {
    @Environment(\.gameDrawerTint) private var gameTint
    let surface: StationSheetSurface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .environment(\.stationSheetSurface, surface)
            .background {
                PublicColor.glassTint.ignoresSafeArea()
                if surface == .solid {
                    LinearGradient(stops: PublicSurface.sheetGroundStops, startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                        .transition(.opacity)
                }
                if let gameTint { GameDrawerGround(tint: gameTint).equatable().ignoresSafeArea() }
            }
            .animation(PublicMotion.reducedToFade(PublicMotion.headFade, reduceMotion), value: surface)
    }
}

#if DEBUG
/// `-StationDrawerTrace` lists, in order, each stop a drawer selects, each stop it lands on and each change of its
/// ground, on the `stationDrawer.trace` element at the top of the sheet, for UI tests. Times are system uptime in ms.
private struct StationDrawerTrace: ViewModifier {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-StationDrawerTrace")
    let selectedLarge: Bool
    let landed: StationOverhang.Stop?
    let surface: StationSheetSurface
    @State private var log: [String] = []

    func body(content: Content) -> some View {
        if Self.enabled {
            content
                .onChange(of: selectedLarge, initial: true) { _, large in note(large ? "select.large" : "select.half") }
                .onChange(of: landed, initial: true) { _, stop in
                    if let stop { note(stop == .large ? "land.large" : "land.half") }
                }
                .onChange(of: surface, initial: true) { _, surface in note(surface == .solid ? "ground.solid" : "ground.glass") }
                .overlay(alignment: .top) {
                    Color.clear.frame(width: 1, height: 1)
                        .accessibilityElement()
                        .accessibilityIdentifier("stationDrawer.trace")
                        .accessibilityValue(log.joined(separator: " "))
                }
        } else {
            content
        }
    }

    private func note(_ event: String) {
        log.append("\(event)@\(Int((ProcessInfo.processInfo.systemUptime * 1000).rounded()))")
    }
}
#endif

#if os(iOS)
private struct DrawerRelease: UIGestureRecognizerRepresentable {
    let atLowestStop: Bool
    let dismiss: () -> Void

    func makeUIGestureRecognizer(context: Context) -> Pan {
        let pan = Pan()
        pan.cancelsTouchesInView = false
        pan.maximumNumberOfTouches = 1
        pan.delegate = pan
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: Pan, context: Context) {
        guard let view = pan.view, let window = view.window else { return }
        let top = view.convert(view.bounds, to: window).minY
        switch pan.state {
        case .began:
            pan.startedAtLowestStop = atLowestStop
            pan.origin = top
            pan.travel = 0
        case .changed:
            pan.travel = top - pan.origin
            pan.lastMove = CACurrentMediaTime()
        case .ended:
            let delta = pan.translation(in: window)
            if pan.startedAtLowestStop, atLowestStop, pan.travel >= 100,
               delta.y > abs(delta.x), pan.velocity(in: window).y > 150,
               CACurrentMediaTime() - pan.lastMove < 0.12 {
                Task { @MainActor in dismiss() }
            }
        default: break
        }
    }

    final class Pan: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
        var startedAtLowestStop = false
        var origin: CGFloat = 0
        var travel: CGFloat = 0
        var lastMove: CFTimeInterval = 0

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
#endif

/// A paged drawer keeps the native back gesture and a stable resting height across destinations.
public struct StationNavigationDrawer<Page: Hashable, Content: View>: View {
    private let path: Binding<[Page]>?
    private let prefersFull: Bool
    private let dismissDisabled: Bool
    private let heroHeight: CGFloat
    private let content: Content

    public init(path: Binding<[Page]>, prefersFull: Bool = false, dismissDisabled: Bool = false,
                heroHeight: CGFloat, @ViewBuilder content: () -> Content) {
        self.path = path
        self.prefersFull = prefersFull
        self.dismissDisabled = dismissDisabled
        self.heroHeight = heroHeight
        self.content = content()
    }

    public init(prefersFull: Bool = false, heroHeight: CGFloat, @ViewBuilder content: () -> Content) where Page == Never {
        path = nil
        self.prefersFull = prefersFull
        dismissDisabled = false
        self.heroHeight = heroHeight
        self.content = content()
    }

    public var body: some View {
        StationDrawer(.heroPeek, layout: .plain, prefersFull: prefersFull, dismissDisabled: dismissDisabled,
                      heroHeight: heroHeight) {
            if let path {
                NavigationStack(path: path) { content }
            } else {
                NavigationStack { content }
            }
        }
    }
}
