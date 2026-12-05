import SwiftUI


public extension PublicSurface {
    static func slab(shape: PublicShape = .continuous(PublicRadius.slab)) -> PublicSurface {
        PublicSurface(shape: shape,
                      paints: [.vertical([(0x2C2E32FF, 0), (0x232528FF, 0.46), (0x1C1D20FF, 1)])],
                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF33), .inset(0, 0, 0, 1, 0xFFFFFF14), .inset(0, -2, 3, 0, 0x00000059),
                                .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 16, 30, -12, 0x000000CC)])
    }

    static func well(radius: CGFloat = PublicRadius.well) -> PublicSurface {
        PublicSurface(shape: .rounded(radius), paints: [.vertical([(0x121315FF, 0), (0x17181BFF, 1)])], shadows: wellFrame)
    }

    static func instrumentWell(radius: CGFloat = PublicRadius.instrument) -> PublicSurface {
        PublicSurface(shape: .rounded(radius), paints: [.vertical([(0x0B0C0EFF, 0), (0x101113FF, 1)])], shadows: wellFrame)
    }

    static let head = PublicSurface(shape: .corners(0, 0, PublicRadius.head, PublicRadius.head),
                                    paints: [.vertical([(0x2C2E32FF, 0), (0x25272BFF, 0.42), (0x1C1D20FF, 1)])],
                                    shadows: [.inset(0, -1, 0, 0, 0xFFFFFF29), .inset(0, -4, 6, 0, 0x00000066),
                                              .outer(0, 1, 0, 0, 0x000000FF), .outer(0, 22, 40, -12, 0x000000D9)])

    static func metalKey(shape: PublicShape = .capsule) -> PublicSurface {
        PublicSurface(shape: shape, paints: [.vertical([(0x3A3D42FF, 0), (0x26282CFF, 0.55), (0x1D1F22FF, 1)])],
                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF2E), .inset(0, 0, 0, 1, 0xFFFFFF1A), .outer(0, 0, 0, 1, 0x000000FF),
                                .outer(0, 4, 10, 0, 0x0000008C)])
    }

    static func litKey(shape: PublicShape = .capsule) -> PublicSurface {
        PublicSurface(shape: shape, paints: [.vertical([(0xFFFFFFFF, 0), (0xECEEF0FF, 0.55), (0xD4D7DBFF, 1)])],
                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFFFF), .inset(0, -2, 0, 0, 0x00000024), .outer(0, 0, 0, 1, 0x000000FF),
                                .outer(0, 0, 16, 0, 0xFFFFFF29), .outer(0, 4, 10, 0, 0x00000099)])
    }

    static func glass(shape: PublicShape = .capsule) -> PublicSurface {
        PublicSurface(shape: shape, paints: [.vertical([(0x464A50D9, 0), (0x26282CD9, 1)])],
                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF38), .inset(0, 0, 0, 1, 0xFFFFFF14), .outer(0, 0, 0, 1, 0x000000B3)])
    }

    static let sheetGround = PublicPaint.vertical([(0x2E3034FF, 0), (0x232528FF, 0.5), (0x1A1B1EFF, 1)])

    private static let wellFrame: [PublicShadow] = [.inset(0, 2, 5, 0, 0x000000BF), .inset(0, 0, 0, 1, 0x00000099),
                                                    .outer(0, 1, 0, 0, 0xFFFFFF12)]
}

public struct PublicSlab<Content: View>: View {
    private let padding: EdgeInsets
    private let content: Content

    public init(padding: EdgeInsets = EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16),
                @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .publicSurface(.slab())
    }
}

public struct PublicWell<Content: View>: View {
    private let padding: EdgeInsets
    private let radius: CGFloat
    private let content: Content

    public init(padding: EdgeInsets = EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14),
                radius: CGFloat = PublicRadius.well, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.radius = radius
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .publicSurface(.well(radius: radius))
    }
}
