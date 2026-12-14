import SwiftUI

/// A quiet placeholder for a line of text. The parent describes the loading operation once.
public struct PublicLoadingLine: View {
    private let width: CGFloat?
    private let height: CGFloat

    public init(width: CGFloat? = nil, height: CGFloat = 12) {
        self.width = width
        self.height = height
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: PublicRadius.loadingBar)
            .fill(PublicColor.white.opacity(0.09))
            .frame(maxWidth: width, minHeight: height, maxHeight: height)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

public struct PublicLoadingIndicator: View {
    private let label: String

    public init(_ label: String) {
        self.label = label
    }

    public var body: some View {
        ProgressView()
            .progressViewStyle(.circular)
            .controlSize(.small)
            .tint(PublicColor.figureDim)
            .accessibilityLabel(label)
    }
}

/// No clock per tile. The existing artwork reveal supplies motion when the image arrives.
struct PublicArtworkSkeleton: View {
    var body: some View {
        LinearGradient(colors: [PublicColor.white.opacity(0.035), PublicColor.white.opacity(0.095),
                                PublicColor.white.opacity(0.045)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .clipShape(.rect(cornerRadius: PublicRadius.loadingBar))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
