import SwiftUI

public struct StationModal<Content: View, Principal: View, Leading: View, Trailing: View, Bottom: View>: View {
    private let title: String?
    private let detents: Set<PresentationDetent>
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
        .environment(\.stationSheetSurface, .solid)
        .interactiveDismissDisabled(isDirty)
        .presentationDetents(detents)
        .presentationDragIndicator(.visible)
        .presentationBackground {
            PublicSurface(shape: .rounded(0), paints: [PublicSurface.sheetGround], shadows: []).equatable()
        }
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
