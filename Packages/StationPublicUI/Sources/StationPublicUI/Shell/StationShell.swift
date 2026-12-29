#if os(iOS)
import StationDesignKit
import SwiftUI
import UIKit

public struct StationShell<Page: View, Header: View, Rows: View, Footer: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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

    @State private var motion: SidebarMotionModel
    @State private var edgeSwipeBlocked = false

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
        _motion = State(initialValue: SidebarMotionModel(isOpen: externalIsOpen?.wrappedValue ?? false))
    }

    public var body: some View {
        GeometryReader { viewport in
            let width = SidebarMotion.width(for: viewport.size.width)
            let top = viewport.safeAreaInsets.top
            let bottom = viewport.safeAreaInsets.bottom
            let height = viewport.size.height + top + bottom
            let radius: CGFloat = UIDevice.current.userInterfaceIdiom == .phone && top >= 44 ? 55 : 0
            let presentsSidebar = motion.presentsSidebar
            let canInteract = motion.canInteractWithSidebar
            let actions = motion.actions

            ZStack(alignment: .leading) {
                PublicColor.sidebarGround.ignoresSafeArea()
                SidebarPanel(
                    sidebarIdentifier: sidebarIdentifier,
                    header: header(actions),
                    rows: rows(actions),
                    footer: footer(actions)
                )
                .environment(\.sidebarActive, presentsSidebar)
                .frame(width: width, height: viewport.size.height)
                .modifier(SidebarPanelOffset(motion: motion, width: width, reduceMotion: reduceMotion))
                .allowsHitTesting(canInteract)
                .accessibilityHidden(!motion.isOpen || motion.isSettling)

                page(actions)
                    .environment(\.publicHeadCover, motion)
                    .accessibilityHidden(presentsSidebar)
                    .allowsHitTesting(!presentsSidebar)
                    .overlay {
                        if presentsSidebar {
                            Button {
                                actions.close()
                            } label: {
                                Rectangle().fill(.clear).contentShape(Rectangle()).ignoresSafeArea()
                            }
                            .buttonStyle(StationShellButtonStyle(prepare: actions.prepareTap))
                            .accessibilityLabel("Close sidebar")
                            .accessibilityIdentifier(closeIdentifier)
                            .disabled(!canInteract)
                        }
                    }
                    .background(pageBackground.ignoresSafeArea())
                    .modifier(SidebarPageMotion(motion: motion, width: width, height: height, radius: radius,
                                                top: top, bottom: bottom, presentsSidebar: presentsSidebar))
            }
            .environment(\.stationShell, actions)
            .gesture(SidebarPan(motion: motion, canOpenFromEdge: canOpenFromEdge && !edgeSwipeBlocked))
            .onChange(of: Layout(width: width, reduceMotion: reduceMotion), initial: true) { _, layout in
                motion.layout(width: layout.width, reduceMotion: layout.reduceMotion, externalIsOpen: externalIsOpen)
            }
            .onChange(of: externalIsOpen?.wrappedValue) { _, requested in
                if let requested { motion.externalOpenChanged(requested) }
            }
            .onPreferenceChange(StationShellEdgeSwipeBlockedKey.self) { blocked in
                edgeSwipeBlocked = blocked
            }
            .onChange(of: presentsSidebar, initial: true) { _, presenting in
                onPresentingChange?(presenting)
            }
        }
        .accessibilityAction(.escape) {
            if motion.isOpen { motion.actions.close() }
        }
    }

    private struct Layout: Equatable {
        let width: CGFloat
        let reduceMotion: Bool
    }
}

/// A recognized pan cancels the press on the button that moves under the finger with the page.
private struct SidebarPan: UIGestureRecognizerRepresentable {
    let motion: SidebarMotionModel
    let canOpenFromEdge: Bool

    func makeUIGestureRecognizer(context: Context) -> Pan {
        let pan = Pan()
        pan.maximumNumberOfTouches = 1
        pan.delegate = pan
        updateUIGestureRecognizer(pan, context: context)
        return pan
    }

    func updateUIGestureRecognizer(_ pan: Pan, context: Context) {
        pan.swipeAt = { [converter = context.converter] point in
            guard !motion.isSettling else { return nil }
            return SidebarSwipe(isOpen: motion.isOpen, canOpenFromEdge: canOpenFromEdge,
                                startX: converter.convert(globalPoint: point).x)
        }
    }

    func handleUIGestureRecognizerAction(_ pan: Pan, context: Context) {
        let translation = pan.lead + pan.translation(in: nil).x
        switch pan.state {
        case .began, .changed: motion.updateDrag(translation: translation)
        case .ended: motion.endDrag(translation: translation, velocity: pan.velocity(in: nil).x)
        case .cancelled, .failed: motion.cancelDrag()
        default: break
        }
    }

    final class Pan: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
        var swipeAt: (CGPoint) -> SidebarSwipe? = { _ in nil }
        private var swipe: SidebarSwipe?
        private(set) var lead: CGFloat = 0

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            swipe = swipeAt(touch.location(in: nil))
            return swipe != nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            let travel = translation(in: nil)
            lead = travel.x
            return swipe?.accepts(travel == .zero ? velocity(in: nil) : travel) == true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other === (other.view as? UIScrollView)?.panGestureRecognizer
        }
    }
}

private struct SidebarPanelOffset: ViewModifier {
    let motion: SidebarMotionModel
    let width: CGFloat
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content.offset(x: reduceMotion ? 0 : -24 * (1 - motion.progress(for: width)))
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

    private struct DestinationBody: View, @MainActor Equatable {
        let selection: Destination
        var body: some View { selection.rootView }
    }

    public var body: some View {
        NavigationStack {
            DestinationBody(selection: selection).equatable()
                .navigationTitle(selection.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    StationDrawerItem(placement: .topBarLeading) {
                        StationShellMenuButton()
                    }
                }
        }
        .onOpenURL { url in
            // A widget can reopen the current root without changing the selection.
            if shell.isOpen, PublicLink(url: url) != nil { shell.close(withHaptic: false) }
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

private struct StationShellEdgeSwipeBlockedKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

extension View {
    func stationShellEdgeSwipeBlocked(_ blocked: Bool) -> some View {
        preference(key: StationShellEdgeSwipeBlockedKey.self, value: blocked)
    }
}

#else
import SwiftUI

extension View {
    func stationShellEdgeSwipeBlocked(_ blocked: Bool) -> some View {
        self
    }
}
#endif
