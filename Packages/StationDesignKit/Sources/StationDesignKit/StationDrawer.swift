import SwiftUI

nonisolated public enum StationDrawerKind: Hashable, Sendable {
    case heroPeek
    case fitted
    case workspace

    public static let heroPeekBottomPadding: CGFloat = 18
    public static let minimumHeroPeekHeight: CGFloat = 220
    public static let minimumFittedHeight: CGFloat = 160

    public func detents(accessibility: Bool, measured: CGFloat? = nil,
                        bottomSafeArea: CGFloat = 0) -> Set<PresentationDetent> {
        if accessibility { return [.large] }
        switch self {
        case .heroPeek:
            if let height = normalizedHeight(measured, bottomSafeArea: bottomSafeArea) {
                return [.height(height), .large]
            }
            return [.medium, .large]
        case .fitted:
            if let height = normalizedHeight(measured, bottomSafeArea: bottomSafeArea) {
                return [.height(height)]
            }
            return [.medium]
        case .workspace:
            return [.large]
        }
    }

    public func preferredDetent(accessibility: Bool, measured: CGFloat? = nil,
                                prefersFull: Bool = false, bottomSafeArea: CGFloat = 0) -> PresentationDetent {
        if accessibility || self == .workspace || prefersFull {
            return .large
        }
        if let height = normalizedHeight(measured, bottomSafeArea: bottomSafeArea) {
            return .height(height)
        }
        return .medium
    }

    public func surface(for detent: PresentationDetent, accessibility: Bool) -> StationSheetSurface {
        if accessibility || self == .workspace || detent == .large {
            return .solid
        }
        return .glass
    }

    public func acceptsMeasurement(at detent: PresentationDetent, accessibility: Bool) -> Bool {
        guard !accessibility else { return false }
        switch self {
        case .heroPeek: return detent != .large
        case .fitted: return true
        case .workspace: return false
        }
    }

    public func normalizedHeight(_ measured: CGFloat?, bottomSafeArea: CGFloat = 0) -> CGFloat? {
        guard let measured, measured.isFinite, measured > 0 else { return nil }
        let safeArea = max(0, bottomSafeArea.isFinite ? bottomSafeArea : 0)
        switch self {
        case .heroPeek:
            return max(Self.minimumHeroPeekHeight, (measured + Self.heroPeekBottomPadding - safeArea).rounded(.up))
        case .fitted:
            return max(Self.minimumFittedHeight, (measured - safeArea).rounded(.up))
        case .workspace:
            return nil
        }
    }
}

nonisolated public enum StationDrawerLayout: Hashable, Sendable {
    case scroll
    case plain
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
}

public extension View {
    func stationHero() -> some View {
        modifier(StationHeroMarker())
    }
}

private struct StationHeroMarker: ViewModifier {
    @Environment(\.stationHeroReporter) private var reporter
    @Environment(\.stationSheetSurface) private var sheetSurface

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Int.self) { proxy in
                Int(proxy.frame(in: .named(StationDrawerSpace.content)).maxY.rounded(.up))
            } action: { bottom in
                guard bottom > 0 else { return }
                reporter?.report(CGFloat(bottom))
            }
            .padding(.bottom, sheetSurface == .glass ? 28 : 0)
    }
}

public struct StationDrawer<Content: View, Footer: View>: View {
    private let kind: StationDrawerKind
    private let layout: StationDrawerLayout
    private let spacing: CGFloat
    private let prefersFull: Bool
    private let content: Content
    private let footer: Footer

    @State private var detent: PresentationDetent
    @State private var measuredHeight: CGFloat?
    @State private var footerHeight: CGFloat = 0
    @State private var bottomSafeArea: CGFloat = 0
    @State private var heroReporter = StationHeroReporter()
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ kind: StationDrawerKind, layout: StationDrawerLayout = .scroll, spacing: CGFloat = 16,
                prefersFull: Bool = false, @ViewBuilder content: () -> Content,
                @ViewBuilder footer: () -> Footer) {
        self.kind = kind
        self.layout = layout
        self.spacing = spacing
        self.prefersFull = prefersFull
        self.content = content()
        self.footer = footer()
        self._detent = State(initialValue: kind.preferredDetent(accessibility: false, measured: nil,
                                                                prefersFull: prefersFull))
    }

    private var accessibility: Bool { typeSize.isAccessibilitySize }

    private var effectiveMeasured: CGFloat? {
        guard let measuredHeight else { return nil }
        return kind == .fitted ? measuredHeight + footerHeight : measuredHeight
    }

    private var activeSurface: StationSheetSurface {
        kind.surface(for: detent, accessibility: accessibility)
    }

    private var activeDetents: Set<PresentationDetent> {
        kind.detents(accessibility: accessibility, measured: effectiveMeasured, bottomSafeArea: bottomSafeArea)
    }

    public var body: some View {
        let _ = (heroReporter.onReport = reportHeroBottom)
        baseBody
            .environment(\.stationSheetSurface, activeSurface)
            .environment(\.stationHeroReporter, heroReporter)
            .preferredColorScheme(.dark)
            .presentationDetents(activeDetents, selection: $detent)
            .presentationDragIndicator(.visible)
            .onAppear {
                if accessibility || prefersFull {
                    detent = .large
                }
            }
            .onChange(of: prefersFull) { _, full in
                if full {
                    detent = .large
                }
            }
            .onChange(of: accessibility) { _, isAccessibility in
                if isAccessibility {
                    detent = .large
                }
            }
    }

    @ViewBuilder
    private var baseBody: some View {
        if kind == .workspace {
            drawerContent
                .presentationBackground {
                    PublicSurface(shape: .rounded(0), paints: [PublicSurface.sheetGround], shadows: []).equatable()
                }
        } else {
            drawerContent
                .background {
                    if activeSurface == .solid {
                        PublicSurface(shape: .rounded(0), paints: [PublicSurface.sheetGround], shadows: [])
                            .equatable()
                            .ignoresSafeArea()
                            .transition(.opacity)
                    }
                }
                .animation(PublicMotion.reducedToFade(PublicMotion.headFade, reduceMotion), value: activeSurface)
        }
    }

    @ViewBuilder
    private var drawerContent: some View {
        let bodyView = Group {
            switch layout {
            case .scroll:
                ScrollView {
                    VStack(alignment: .leading, spacing: spacing) {
                        content
                    }
                    .padding(EdgeInsets(top: 22, leading: PublicMetric.gutter,
                                        bottom: Footer.self == EmptyView.self ? 22 : 16,
                                        trailing: PublicMetric.gutter))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .coordinateSpace(name: StationDrawerSpace.content)
                    .onGeometryChange(for: Int.self) { proxy in
                        Int(proxy.size.height.rounded(.up))
                    } action: { height in
                        guard kind == .fitted, height > 0 else { return }
                        applyMeasurement(CGFloat(height))
                    }
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            case .plain:
                content
                    .coordinateSpace(name: StationDrawerSpace.content)
            }
        }

        if Footer.self == EmptyView.self {
            bodyView
                .onGeometryChange(for: Int.self) { proxy in
                    Int(proxy.safeAreaInsets.bottom.rounded())
                } action: { inset in
                    applyBottomSafeArea(CGFloat(max(0, inset)))
                }
        } else {
            bodyView
                .onGeometryChange(for: Int.self) { proxy in
                    Int(proxy.safeAreaInsets.bottom.rounded())
                } action: { inset in
                    applyBottomSafeArea(CGFloat(max(0, inset)))
                }
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    footer
                        .onGeometryChange(for: Int.self) { proxy in
                            Int(proxy.size.height.rounded(.up))
                        } action: { height in
                            let value = CGFloat(max(0, height))
                            if value != footerHeight {
                                footerHeight = value
                                syncDetentAfterMeasurement()
                            }
                        }
                }
        }
    }

    private func reportHeroBottom(_ bottom: CGFloat) {
        guard kind == .heroPeek else { return }
        applyMeasurement(bottom)
    }

    private func applyMeasurement(_ raw: CGFloat) {
        guard kind.acceptsMeasurement(at: detent, accessibility: accessibility) else { return }
        guard abs((measuredHeight ?? 0) - raw) >= 1 else { return }
        measuredHeight = raw
        syncDetentAfterMeasurement()
    }

    private func applyBottomSafeArea(_ inset: CGFloat) {
        guard abs(bottomSafeArea - inset) >= 1 else { return }
        bottomSafeArea = inset
        syncDetentAfterMeasurement()
    }

    private func syncDetentAfterMeasurement() {
        guard kind.acceptsMeasurement(at: detent, accessibility: accessibility), !prefersFull else { return }
        if let height = kind.normalizedHeight(effectiveMeasured, bottomSafeArea: bottomSafeArea) {
            detent = .height(height)
        }
    }
}

public extension StationDrawer where Footer == EmptyView {
    init(_ kind: StationDrawerKind, layout: StationDrawerLayout = .scroll, spacing: CGFloat = 16,
         prefersFull: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(kind, layout: layout, spacing: spacing, prefersFull: prefersFull,
                  content: content, footer: { EmptyView() })
    }
}

public struct StationHeroAction<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        let actions = HStack(spacing: 4) {
            content
        }
        .frame(height: 34)
        .padding(.horizontal, 4)
        .stationInteractiveGlass(in: Capsule())
        #if os(iOS)
        if #available(iOS 26.0, *) {
            GlassEffectContainer { actions }
        } else {
            actions
        }
        #else
        actions
        #endif
    }
}

public extension View {
    @ViewBuilder
    func stationInteractiveGlass(in shape: some Shape) -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
        }
        #else
        background(.ultraThinMaterial, in: shape)
        #endif
    }
}

public struct StationOfflinePill: View {
    private let savedText: String

    public init(savedText: String) {
        self.savedText = savedText
    }

    public var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(PublicColor.amber)
                .frame(width: 7, height: 7)
                .publicCastShadow(PublicColor.amber.opacity(0.7), radius: 3, shape: .capsule)
            HStack(spacing: 5) {
                Text("Offline").publicText(PublicTextStyle(12.5, .semibold, maxScale: 1.15))
                Text("·").publicText(PublicTextStyle(12.5, color: PublicColor.muted, maxScale: 1.15))
                Text("saved \(savedText)").publicText(PublicTextStyle(12.5, tabular: true, color: PublicColor.muted, maxScale: 1.15))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
        .publicSurface(.drawerPill())
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Offline, saved \(savedText)")
        .accessibilityIdentifier("companion.offline.status")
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
