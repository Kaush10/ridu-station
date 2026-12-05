import SwiftUI

nonisolated public enum PublicSheetSize: Hashable, Sendable {
    case content
    case fitted(PresentationDetent)
    case full

    func detents(accessibility: Bool, measured: CGFloat? = nil) -> Set<PresentationDetent> {
        if accessibility { return [.large] }
        switch self {
        case .content: return [measured.map { .height($0) } ?? .medium]
        case .fitted(let detent): return [detent]
        case .full: return [.large]
        }
    }
}

public struct PublicSheet<Content: View, Action: View>: View {
    private let title: String
    private let size: PublicSheetSize
    private let content: Content
    private let action: Action
    /// The bar above the content (a height detent adds the home indicator's room itself), and the content's height.
    @State private var bar: CGFloat?
    @State private var contentHeight: CGFloat?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    /// `action` is the right-hand toolbar item: a `Button` with a label or an SF Symbol.
    public init(_ title: String, size: PublicSheetSize = .content, @ViewBuilder content: () -> Content,
                @ViewBuilder action: () -> Action) {
        self.title = title
        self.size = size
        self.content = content()
        self.action = action()
    }

    private var measured: CGFloat? {
        guard let bar, let contentHeight else { return nil }
        return (bar + contentHeight).rounded(.up)
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    content
                }
                .padding(EdgeInsets(top: 6, leading: PublicMetric.gutter, bottom: 22, trailing: PublicMetric.gutter))
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { bar = $0 }
            .navigationTitle(title)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
                if Action.self != EmptyView.self {
                    ToolbarItem(placement: .primaryAction) { action }
                }
            }
        }
        .presentationDetents(size.detents(accessibility: typeSize.isAccessibilitySize, measured: measured))
        .presentationDragIndicator(.visible)
        .presentationBackground {
            PublicSurface(shape: .rounded(0), paints: [PublicSurface.sheetGround], shadows: []).equatable()
        }
        .preferredColorScheme(.dark)
    }
}

public extension PublicSheet where Action == EmptyView {
    init(_ title: String, size: PublicSheetSize = .content, @ViewBuilder content: () -> Content) {
        self.init(title, size: size, content: content, action: { EmptyView() })
    }
}
