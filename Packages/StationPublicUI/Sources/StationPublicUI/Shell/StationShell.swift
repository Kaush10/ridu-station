#if os(iOS)
import StationDesignKit
import SwiftUI
import UIKit

public struct StationShell<Page: View, Header: View, Rows: View, Footer: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    private let externalIsOpen: Binding<Bool>?
    private let canOpenFromEdge: Bool
    private let pageBackground: Color
    private let sidebarIdentifier: String
    private let closeIdentifier: String
    private let onPresentingChange: ((Bool) -> Void)?
    private let page: (StationShellActions) -> Page
    private let header: (StationShellActions) -> Header
    private let rows: (StationShellActions) -> Rows
    private let footer: (StationShellActions) -> Footer

    @State private var offset: CGFloat = 0
    @State private var hasLaidOut = false
    @State private var isOpen: Bool
    @State private var isSettling = false
    @State private var targetOpen = false
    @State private var pendingExternalOpen: Bool?
    @State private var drag: SidebarDrag?
    @GestureState private var tracking = false
    @State private var capture = SidebarPageCapture()
    @State private var blurredPage: UIImage?
    @State private var showsReducedBlur = false
    @State private var shadow: UIImage?
    @State private var haptics = SidebarHaptics()

    private let coordinateSpace = "sidebar"
    private var presentsSidebar: Bool { isOpen || isSettling || drag != nil }

    public init(
        isOpen: Binding<Bool>,
        canOpenFromEdge: Bool = true,
        pageBackground: Color = PublicColor.ground,
        sidebarIdentifier: String = "sidebar",
        closeIdentifier: String = "sidebar.close",
        onPresentingChange: ((Bool) -> Void)? = nil,
        @ViewBuilder page: @escaping (StationShellActions) -> Page,
        @ViewBuilder header: @escaping (StationShellActions) -> Header,
        @ViewBuilder rows: @escaping (StationShellActions) -> Rows,
        @ViewBuilder footer: @escaping (StationShellActions) -> Footer
    ) {
        self.init(
            externalIsOpen: isOpen,
            canOpenFromEdge: canOpenFromEdge,
            pageBackground: pageBackground,
            sidebarIdentifier: sidebarIdentifier,
            closeIdentifier: closeIdentifier,
            onPresentingChange: onPresentingChange,
            page: page,
            header: header,
            rows: rows,
            footer: footer
        )
    }

    private init(
        externalIsOpen: Binding<Bool>?,
        canOpenFromEdge: Bool,
        pageBackground: Color,
        sidebarIdentifier: String,
        closeIdentifier: String,
        onPresentingChange: ((Bool) -> Void)?,
        @ViewBuilder page: @escaping (StationShellActions) -> Page,
        @ViewBuilder header: @escaping (StationShellActions) -> Header,
        @ViewBuilder rows: @escaping (StationShellActions) -> Rows,
        @ViewBuilder footer: @escaping (StationShellActions) -> Footer
    ) {
        self.externalIsOpen = externalIsOpen
        self.canOpenFromEdge = canOpenFromEdge
        self.pageBackground = pageBackground
        self.sidebarIdentifier = sidebarIdentifier
        self.closeIdentifier = closeIdentifier
        self.onPresentingChange = onPresentingChange
        self.page = page
        self.header = header
        self.rows = rows
        self.footer = footer
        _isOpen = State(initialValue: externalIsOpen?.wrappedValue ?? false)
    }

    public var body: some View {
        GeometryReader { viewport in
            let width = SidebarMotion.width(for: viewport.size.width)
            let drawnOffset = (!hasLaidOut && isOpen) ? width : offset
            let progress = drawnOffset / max(1, width)
            let top = viewport.safeAreaInsets.top
            let height = viewport.size.height + top + viewport.safeAreaInsets.bottom
            let radius: CGFloat = UIDevice.current.userInterfaceIdiom == .phone && top >= 44 ? 55 : 0
            let shape = UnevenRoundedRectangle(
                topLeadingRadius: presentsSidebar ? radius : 0,
                bottomLeadingRadius: presentsSidebar ? radius : 0,
                style: .circular
            )
            let actions = shellActions(width: width)

            ZStack(alignment: .leading) {
                PublicColor.sidebarGround.ignoresSafeArea()
                SidebarPanel(
                    sidebarIdentifier: sidebarIdentifier,
                    header: header(actions),
                    rows: rows(actions),
                    footer: footer(actions)
                )
                .frame(width: width, height: viewport.size.height)
                .offset(x: reduceMotion ? 0 : -24 * (1 - min(1, max(0, progress))))
                .allowsHitTesting(isOpen && !isSettling && drag == nil)
                .accessibilityHidden(!isOpen || isSettling)

                page(actions)
                    .accessibilityHidden(presentsSidebar)
                    .allowsHitTesting(!presentsSidebar)
                    .overlay {
                        if presentsSidebar {
                            Button {
                                settle(open: false, width: width, tap: true)
                            } label: {
                                Rectangle().fill(.clear).contentShape(Rectangle()).ignoresSafeArea()
                            }
                            .buttonStyle(StationShellButtonStyle(prepare: haptics.prepareTap))
                            .accessibilityLabel("Close sidebar")
                            .accessibilityIdentifier(closeIdentifier)
                            .disabled(!isOpen || isSettling || drag != nil)
                        }
                    }
                    .background(pageBackground.ignoresSafeArea())
                    .overlay(alignment: .topLeading) {
                        SidebarPageEffects(progress: progress, page: blurredPage, radius: radius,
                                           showBlur: showsReducedBlur, reduceMotion: reduceMotion, displayScale: displayScale)
                            .frame(width: viewport.size.width, height: height)
                            .offset(y: -top)
                    }
                    .mask { shape.ignoresSafeArea() }
                    .background(alignment: .topLeading) {
                        if let shadow {
                            Image(uiImage: shadow)
                                .offset(x: -SidebarPageShadow.margin, y: -top)
                                .opacity(min(1, max(0, progress)))
                                .accessibilityHidden(true)
                                .allowsHitTesting(false)
                        }
                    }
                    .offset(x: drawnOffset)
            }
            .environment(\.stationShell, actions)
            .background {
                SidebarCaptureAnchor(capture: capture)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            .coordinateSpace(.named(coordinateSpace))
            .simultaneousGesture(dragGesture(width: width))
            .onAppear {
                hasLaidOut = true
                if isOpen {
                    offset = width
                    showsReducedBlur = true
                }
            }
            .onChange(of: tracking) { _, active in
                if !active, let drag {
                    self.drag = nil
                    settle(open: drag.wasOpen, width: width)
                }
            }
            .onChange(of: width) { _, width in
                if isOpen && !isSettling && drag == nil { offset = width }
            }
            .onChange(of: externalIsOpen?.wrappedValue) { _, requested in
                guard let requested, requested != isOpen else { return }
                if isSettling {
                    if requested != targetOpen { pendingExternalOpen = requested }
                    return
                }
                if drag == nil {
                    settle(open: requested, width: width)
                }
            }
            .onChange(of: presentsSidebar, initial: true) { _, presenting in
                onPresentingChange?(presenting)
            }
            .task {
                if isOpen && blurredPage == nil {
                    blurredPage = capture.blurredPage()
                }
            }
            .task(id: ScreenEdge(height: height, radius: radius)) {
                shadow = SidebarPageShadow.render(height: height, radius: radius)
            }
        }
        .accessibilityAction(.escape) {
            if isOpen { settle(open: false, width: max(offset, 1), tap: true) }
        }
    }

    private func shellActions(width: CGFloat) -> StationShellActions {
        StationShellActions(
            isOpen: isOpen,
            isPresentingSidebar: presentsSidebar,
            open: { tap in settle(open: true, width: width, tap: tap) },
            close: { tap in settle(open: false, width: width, tap: tap) },
            select: { changed, action in
                if changed { haptics.selection.selectionChanged() }
                settle(open: false, width: width, completion: action)
            },
            closeAndPerform: { action in
                settle(open: false, width: width, completion: action)
            },
            prepareTap: haptics.prepareTap,
            prepareSelection: haptics.prepareSelection
        )
    }

    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named(coordinateSpace))
            .updating($tracking) { _, active, _ in active = true }
            .onChanged { value in
                guard !isSettling else { return }
                if drag == nil {
                    guard abs(value.translation.width) > abs(value.translation.height),
                          isOpen || (canOpenFromEdge && value.startLocation.x <= 28 && value.translation.width > 0) else { return }
                    if !isOpen { blurredPage = capture.blurredPage() }
                    haptics.rigid.prepare()
                    drag = SidebarDrag(wasOpen: isOpen, width: width)
                }
                guard var drag else { return }
                offset = drag.position(translation: value.translation.width)
                if drag.crossesCommitPoint(translation: value.translation.width) {
                    haptics.rigid.impactOccurred(intensity: 0.55)
                    haptics.rigid.prepare()
                }
                self.drag = drag
            }
            .onEnded { value in
                guard let drag else { return }
                self.drag = nil
                let open = drag.opens(translation: value.translation.width, velocity: value.velocity.width)
                settle(open: open, width: width, velocity: value.velocity.width)
            }
    }

    private func settle(open: Bool, width: CGFloat, velocity: CGFloat = 0, tap: Bool = false,
                        completion: (() -> Void)? = nil) {
        guard !isSettling else { return }
        targetOpen = open
        if open && blurredPage == nil { blurredPage = capture.blurredPage() }

        let target = open ? width : 0
        let speed = SidebarMotion.initialVelocity(velocity, from: offset, to: target)
        let animation: Animation = if reduceMotion {
            PublicMotion.sidebarReduced
        } else if speed != 0 {
            .interpolatingSpring(PublicMotion.sidebarSpring, initialVelocity: speed)
        } else {
            PublicMotion.sidebarSnap
        }
        isSettling = true
        if !open { showsReducedBlur = false }
        withAnimation(animation, completionCriteria: .removed) {
            offset = target
        } completion: {
            isOpen = open
            if let externalIsOpen, externalIsOpen.wrappedValue != open {
                externalIsOpen.wrappedValue = open
            }
            isSettling = false
            showsReducedBlur = open
            if !open { blurredPage = nil }
            if tap { haptics.soft.impactOccurred(intensity: 0.4) }
            completion?()
            if let pending = pendingExternalOpen {
                pendingExternalOpen = nil
                if pending != isOpen {
                    settle(open: pending, width: width)
                }
            }
        }
    }

    private struct ScreenEdge: Equatable {
        let height: CGFloat
        let radius: CGFloat
    }
}

public extension StationShell where Footer == EmptyView {
    init(
        isOpen: Binding<Bool>,
        canOpenFromEdge: Bool = true,
        pageBackground: Color = PublicColor.ground,
        sidebarIdentifier: String = "sidebar",
        closeIdentifier: String = "sidebar.close",
        onPresentingChange: ((Bool) -> Void)? = nil,
        @ViewBuilder page: @escaping (StationShellActions) -> Page,
        @ViewBuilder header: @escaping (StationShellActions) -> Header,
        @ViewBuilder rows: @escaping (StationShellActions) -> Rows
    ) {
        self.init(
            isOpen: isOpen,
            canOpenFromEdge: canOpenFromEdge,
            pageBackground: pageBackground,
            sidebarIdentifier: sidebarIdentifier,
            closeIdentifier: closeIdentifier,
            onPresentingChange: onPresentingChange,
            page: page,
            header: header,
            rows: rows,
            footer: { _ in EmptyView() }
        )
    }
}

public struct StationShellNavigationPage<Destination: StationShellDestination>: View {
    private let selection: Destination
    @Environment(\.stationShell) private var shell

    public init(selection: Destination) {
        self.selection = selection
    }

    public var body: some View {
        NavigationStack {
            selection.rootView
                .navigationTitle(selection.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        StationShellMenuButton()
                    }
                }
        }
        .onChange(of: selection) { _, _ in
            if shell.isOpen { shell.close(withHaptic: false) }
        }
    }
}

public extension StationShell {
    init<Destination: StationShellDestination, ExtraFooter: View>(
        selection: Binding<Destination>,
        sections: [StationShellSection<Destination>],
        fallbackTitle: String = "Ridu Station",
        onOpenSettings: (() -> Void)? = nil,
        onOpenAccount: @escaping (Destination) -> Void,
        @ViewBuilder footer: @escaping () -> ExtraFooter
    ) where Page == StationShellNavigationPage<Destination>,
            Header == StationShellAccountHeader,
            Rows == StationShellDestinationList<Destination>,
            Footer == StationShellBatteryFooter<ExtraFooter> {
        self.init(
            externalIsOpen: nil,
            canOpenFromEdge: true,
            pageBackground: PublicColor.ground,
            sidebarIdentifier: "sidebar",
            closeIdentifier: "sidebar.close",
            onPresentingChange: nil,
            page: { _ in StationShellNavigationPage(selection: selection.wrappedValue) },
            header: { _ in
                StationShellAccountHeader(fallbackTitle: fallbackTitle, openSettings: onOpenSettings) {
                    onOpenAccount(selection.wrappedValue)
                }
            },
            rows: { _ in
                StationShellDestinationList(selection: selection, sections: sections)
            },
            footer: { _ in
                StationShellBatteryFooter(footer: footer)
            }
        )
    }

    init<Destination: StationShellDestination, ExtraFooter: View>(
        selection: Binding<Destination>,
        destinations: [Destination],
        fallbackTitle: String = "Ridu Station",
        onOpenSettings: (() -> Void)? = nil,
        onOpenAccount: @escaping (Destination) -> Void,
        @ViewBuilder footer: @escaping () -> ExtraFooter
    ) where Page == StationShellNavigationPage<Destination>,
            Header == StationShellAccountHeader,
            Rows == StationShellDestinationList<Destination>,
            Footer == StationShellBatteryFooter<ExtraFooter> {
        self.init(
            selection: selection,
            sections: [StationShellSection(id: "default", destinations: destinations)],
            fallbackTitle: fallbackTitle,
            onOpenSettings: onOpenSettings,
            onOpenAccount: onOpenAccount,
            footer: footer
        )
    }

    init<Destination: StationShellDestination>(
        selection: Binding<Destination>,
        sections: [StationShellSection<Destination>],
        fallbackTitle: String = "Ridu Station",
        onOpenSettings: (() -> Void)? = nil,
        onOpenAccount: @escaping (Destination) -> Void
    ) where Page == StationShellNavigationPage<Destination>,
            Header == StationShellAccountHeader,
            Rows == StationShellDestinationList<Destination>,
            Footer == StationShellBatteryFooter<EmptyView> {
        self.init(
            selection: selection,
            sections: sections,
            fallbackTitle: fallbackTitle,
            onOpenSettings: onOpenSettings,
            onOpenAccount: onOpenAccount,
            footer: { EmptyView() }
        )
    }

    init<Destination: StationShellDestination>(
        selection: Binding<Destination>,
        destinations: [Destination],
        fallbackTitle: String = "Ridu Station",
        onOpenSettings: (() -> Void)? = nil,
        onOpenAccount: @escaping (Destination) -> Void
    ) where Page == StationShellNavigationPage<Destination>,
            Header == StationShellAccountHeader,
            Rows == StationShellDestinationList<Destination>,
            Footer == StationShellBatteryFooter<EmptyView> {
        self.init(
            selection: selection,
            destinations: destinations,
            fallbackTitle: fallbackTitle,
            onOpenSettings: onOpenSettings,
            onOpenAccount: onOpenAccount,
            footer: { EmptyView() }
        )
    }
}

@MainActor
private final class SidebarHaptics {
    let rigid = UIImpactFeedbackGenerator(style: .rigid)
    let soft = UIImpactFeedbackGenerator(style: .soft)
    let selection = UISelectionFeedbackGenerator()

    func prepareTap() { soft.prepare() }
    func prepareSelection() { selection.prepare() }
}
#endif
