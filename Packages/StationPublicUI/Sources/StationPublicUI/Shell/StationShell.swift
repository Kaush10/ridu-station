#if os(iOS)
import StationDesignKit
import SwiftUI
import UIKit

public struct StationShell<Destination: StationShellDestination, Footer: View>: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Binding private var selection: Destination

    private let sections: [StationShellSection<Destination>]
    private let fallbackTitle: String
    private let onOpenAccount: (Destination) -> Void
    private let footer: Footer

    @State private var offset: CGFloat = 0
    @State private var isOpen = false
    @State private var isSettling = false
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
        selection: Binding<Destination>,
        sections: [StationShellSection<Destination>],
        fallbackTitle: String = "Ridu Station",
        onOpenAccount: @escaping (Destination) -> Void,
        @ViewBuilder footer: () -> Footer
    ) {
        _selection = selection
        self.sections = sections
        self.fallbackTitle = fallbackTitle
        self.onOpenAccount = onOpenAccount
        self.footer = footer()
    }

    public init(
        selection: Binding<Destination>,
        destinations: [Destination],
        fallbackTitle: String = "Ridu Station",
        onOpenAccount: @escaping (Destination) -> Void,
        @ViewBuilder footer: () -> Footer
    ) {
        self.init(
            selection: selection,
            sections: [StationShellSection(id: "default", destinations: destinations)],
            fallbackTitle: fallbackTitle,
            onOpenAccount: onOpenAccount,
            footer: footer
        )
    }

    public var body: some View {
        GeometryReader { viewport in
            let width = SidebarMotion.width(for: viewport.size.width)
            let progress = offset / max(1, width)
            let top = viewport.safeAreaInsets.top
            let height = viewport.size.height + top + viewport.safeAreaInsets.bottom
            let radius: CGFloat = UIDevice.current.userInterfaceIdiom == .phone && top >= 44 ? 55 : 0
            let shape = UnevenRoundedRectangle(
                topLeadingRadius: presentsSidebar ? radius : 0,
                bottomLeadingRadius: presentsSidebar ? radius : 0,
                style: .circular
            )

            ZStack(alignment: .leading) {
                PublicColor.sidebarGround.ignoresSafeArea()
                SidebarPanel(
                    selection: selection, sections: sections, inputs: station.inputs,
                    fallbackTitle: fallbackTitle, footer: footer,
                    prepareSelection: haptics.prepareSelection,
                    select: { destination in
                        if destination != selection { haptics.selection.selectionChanged() }
                        settle(open: false, width: width) { selection = destination }
                    },
                    openAccount: { settle(open: false, width: width) { onOpenAccount(selection) } }
                )
                .frame(width: width, height: viewport.size.height)
                .offset(x: reduceMotion ? 0 : -24 * (1 - min(1, max(0, progress))))
                .allowsHitTesting(isOpen && !isSettling && drag == nil)
                .accessibilityHidden(!isOpen || isSettling)

                page(width: width)
                    .background(PublicColor.ground.ignoresSafeArea())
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
                        }
                    }
                    .offset(x: offset)
            }
            .background { SidebarCaptureAnchor(capture: capture).accessibilityHidden(true) }
            .coordinateSpace(.named(coordinateSpace))
            .simultaneousGesture(dragGesture(width: width))
            .onChange(of: tracking) { _, active in
                if !active, let drag {
                    self.drag = nil
                    settle(open: drag.wasOpen, width: width)
                }
            }
            .onChange(of: width) { _, width in
                if isOpen && !isSettling && drag == nil { offset = width }
            }
            .onChange(of: selection) { _, _ in
                if isOpen { settle(open: false, width: width) }
            }
            .task(id: ScreenEdge(height: height, radius: radius)) {
                shadow = SidebarPageShadow.render(height: height, radius: radius)
            }
        }
        .accessibilityAction(.escape) {
            if isOpen { settle(open: false, width: offset, tap: true) }
        }
    }

    private func page(width: CGFloat) -> some View {
        NavigationStack {
            selection.rootView
                .navigationTitle(selection.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Menu", systemImage: "sidebar.left") {
                            settle(open: true, width: width, tap: true)
                        }
                        .buttonStyle(SidebarButtonStyle(prepare: haptics.prepareTap))
                        .accessibilityIdentifier("sidebar.open")
                    }
                }
        }
        .accessibilityHidden(presentsSidebar)
        .allowsHitTesting(!presentsSidebar)
        .overlay {
            if presentsSidebar {
                Button {
                    settle(open: false, width: width, tap: true)
                } label: {
                    Rectangle().fill(.clear).contentShape(Rectangle()).ignoresSafeArea()
                }
                .buttonStyle(SidebarButtonStyle(prepare: haptics.prepareTap))
                .accessibilityLabel("Close sidebar")
                .accessibilityIdentifier("sidebar.close")
                .disabled(!isOpen || isSettling || drag != nil)
            }
        }
    }

    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named(coordinateSpace))
            .updating($tracking) { _, active, _ in active = true }
            .onChanged { value in
                guard !isSettling else { return }
                if drag == nil {
                    guard abs(value.translation.width) > abs(value.translation.height),
                          isOpen || (value.startLocation.x <= 28 && value.translation.width > 0) else { return }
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
            isSettling = false
            showsReducedBlur = open
            if !open { blurredPage = nil }
            if tap { haptics.soft.impactOccurred(intensity: 0.4) }
            completion?()
        }
    }

    private struct ScreenEdge: Equatable {
        let height: CGFloat
        let radius: CGFloat
    }
}

public extension StationShell where Footer == EmptyView {
    init(
        selection: Binding<Destination>,
        sections: [StationShellSection<Destination>],
        fallbackTitle: String = "Ridu Station",
        onOpenAccount: @escaping (Destination) -> Void
    ) {
        self.init(
            selection: selection,
            sections: sections,
            fallbackTitle: fallbackTitle,
            onOpenAccount: onOpenAccount,
            footer: { EmptyView() }
        )
    }

    init(
        selection: Binding<Destination>,
        destinations: [Destination],
        fallbackTitle: String = "Ridu Station",
        onOpenAccount: @escaping (Destination) -> Void
    ) {
        self.init(
            selection: selection,
            destinations: destinations,
            fallbackTitle: fallbackTitle,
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
