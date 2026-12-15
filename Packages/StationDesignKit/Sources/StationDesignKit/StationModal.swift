import SwiftUI

public struct StationModal<Content: View, Principal: View, Leading: View, Trailing: View, Bottom: View>: View {
    private let title: String?
    private let detents: Set<PresentationDetent>
    @State private var selection: PresentationDetent
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private let isDirty: Bool
    private let content: Content
    private let principal: Principal
    private let leading: Leading
    private let trailing: Trailing
    private let bottom: Bottom

    public init(title: String? = nil, detents: Set<PresentationDetent> = [.large], isDirty: Bool = false,
                @ViewBuilder content: () -> Content,
                @ViewBuilder principal: () -> Principal,
                @ViewBuilder leading: () -> Leading,
                @ViewBuilder trailing: () -> Trailing,
                @ViewBuilder bottom: () -> Bottom) {
        self.title = title
        self.detents = detents
        _selection = State(initialValue: detents.contains(.medium) ? .medium : .large)
        self.isDirty = isDirty
        self.content = content()
        self.principal = principal()
        self.leading = leading()
        self.trailing = trailing()
        self.bottom = bottom()
    }

    public var body: some View {
        NavigationStack {
            titledContent
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    if Leading.self != EmptyView.self {
                        ToolbarItem(placement: .cancellationAction) { leading }
                    }
                    if Principal.self != EmptyView.self {
                        ToolbarItem(placement: .principal) { principal }
                    }
                    if Trailing.self != EmptyView.self {
                        #if os(iOS)
                        ToolbarItem(placement: .topBarTrailing) { trailing }
                        #else
                        ToolbarItem(placement: .confirmationAction) { trailing }
                        #endif
                    }
                    #if os(iOS)
                    if Bottom.self != EmptyView.self {
                        ToolbarItem(placement: .bottomBar) { bottom }
                    }
                    #endif
                }
        }
        .stationSheetGround(selection == .large || reduceTransparency ? .solid : .glass)
        .interactiveDismissDisabled(isDirty)
        .presentationDetents(detents, selection: $selection)
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var titledContent: some View {
        if let title {
            content.navigationTitle(title)
        } else {
            content
        }
    }
}

public extension StationModal where Principal == EmptyView, Bottom == EmptyView {
    init(_ title: String, detents: Set<PresentationDetent> = [.large], isDirty: Bool = false,
         @ViewBuilder content: () -> Content,
         @ViewBuilder leading: () -> Leading,
         @ViewBuilder trailing: () -> Trailing) {
        self.init(title: title, detents: detents, isDirty: isDirty, content: content,
                  principal: { EmptyView() }, leading: leading, trailing: trailing, bottom: { EmptyView() })
    }
}

public extension StationModal where Principal == EmptyView, Trailing == EmptyView, Bottom == EmptyView {
    init(_ title: String, detents: Set<PresentationDetent> = [.large], isDirty: Bool = false,
         @ViewBuilder content: () -> Content,
         @ViewBuilder leading: () -> Leading) {
        self.init(title: title, detents: detents, isDirty: isDirty, content: content,
                  principal: { EmptyView() }, leading: leading, trailing: { EmptyView() }, bottom: { EmptyView() })
    }
}

/// An editor that owns its navigation path and adjusts its height to the current step.
public extension View {
    func stationEditorPresentation(_ detents: Set<PresentationDetent>) -> some View {
        presentationDetents(detents)
            .presentationCornerRadius(34)
            .presentationDragIndicator(.visible)
            .preferredColorScheme(.dark)
    }
}

public struct StationEditorCancel: ToolbarContent {
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", role: .cancel) { dismiss() }
                .buttonStyle(.publicKey(.metal, compact: true))
                .fixedSize()
        }
        .sharedBackgroundVisibility(.hidden)
    }
}
