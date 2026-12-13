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
    @GestureState private var tracking = false

    private let coordinateSpace = "sidebar"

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
                .frame(width: width, height: viewport.size.height)
                .modifier(SidebarPanelOffset(motion: motion, width: width, reduceMotion: reduceMotion))
                .allowsHitTesting(canInteract)
                .accessibilityHidden(!motion.isOpen || motion.isSettling)

                page(actions)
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
            .coordinateSpace(.named(coordinateSpace))
            .simultaneousGesture(dragGesture)
            .onChange(of: Layout(width: width, reduceMotion: reduceMotion), initial: true) { _, layout in
                motion.layout(width: layout.width, reduceMotion: layout.reduceMotion, externalIsOpen: externalIsOpen)
            }
            .onChange(of: tracking) { _, active in
                if !active { motion.cancelDrag() }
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

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named(coordinateSpace))
            .updating($tracking) { _, active, _ in active = true }
            .onChanged { value in
                motion.updateDrag(translation: value.translation, startX: value.startLocation.x,
                                  canOpenFromEdge: canOpenFromEdge && !edgeSwipeBlocked)
            }
            .onEnded { value in
                motion.endDrag(translation: value.translation.width, velocity: value.velocity.width)
            }
    }

    private struct Layout: Equatable {
        let width: CGFloat
        let reduceMotion: Bool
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

    public var body: some View {
        NavigationStack {
            selection.rootView
                .navigationTitle(selection.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        StationShellMenuButton().stationToolbarGlass()
                    }
                    .sharedBackgroundVisibility(.hidden)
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
