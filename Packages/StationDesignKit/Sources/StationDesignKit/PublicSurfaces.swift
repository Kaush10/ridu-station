import SwiftUI


public extension PublicSurface {
    static func slab(shape: PublicShape = .continuous(PublicRadius.slab)) -> PublicSurface {
        PublicSurface(shape: shape,
                      paints: [.vertical([(0x2C2E32FF, 0), (0x232528FF, 0.46), (0x1C1D20FF, 1)])],
                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF33), .inset(0, 0, 0, 1, 0xFFFFFF14), .inset(0, -2, 3, 0, 0x00000059),
                                .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 16, 30, -12, 0x000000CC)],
                      glassRole: .tile)
    }

    static func well(radius: CGFloat = PublicRadius.well) -> PublicSurface {
        PublicSurface(shape: .rounded(radius), paints: [.vertical([(0x121315FF, 0), (0x17181BFF, 1)])],
                      shadows: wellFrame, glassRole: .well)
    }

    static func drawerGroup(radius: CGFloat = PublicRadius.instrument) -> PublicSurface {
        PublicSurface(shape: .rounded(radius), paints: [.vertical([(0x121315FF, 0), (0x17181BFF, 1)])],
                      shadows: wellFrame, glassRole: .group)
    }

    static func drawerTile(radius: CGFloat = PublicRadius.instrument) -> PublicSurface {
        PublicSurface(shape: .rounded(radius), paints: [.vertical([(0x121315FF, 0), (0x17181BFF, 1)])],
                      shadows: wellFrame, glassRole: .tile)
    }

    static func drawerPill() -> PublicSurface {
        PublicSurface(shape: .capsule, paints: [.vertical([(0x121315FF, 0), (0x17181BFF, 1)])],
                      shadows: wellFrame, glassRole: .pill)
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
                                .outer(0, 4, 10, 0, 0x0000008C)],
                      glassRole: .key)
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

    static func glassGroup(shape: PublicShape = .continuous(PublicRadius.drawerGroup)) -> PublicSurface {
        PublicSurface(shape: shape, paints: [.solid(Color(rgba: 0xFFFFFF0D))],
                      shadows: [.inset(0, 0, 0, 1, 0xFFFFFF12)])
    }

    static func glassTile(shape: PublicShape = .continuous(PublicRadius.drawerTile)) -> PublicSurface {
        PublicSurface(shape: shape, paints: [.solid(Color(rgba: 0xFFFFFF0F))],
                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF1F), .inset(0, 0, 0, 1, 0xFFFFFF14)])
    }

    static func glassWell(shape: PublicShape = .rounded(PublicRadius.drawerTile)) -> PublicSurface {
        PublicSurface(shape: shape, paints: [.solid(Color(rgba: 0x00000033))],
                      shadows: [.inset(0, 0, 0, 1, 0xFFFFFF12)])
    }

    static func glassKey(shape: PublicShape = .capsule) -> PublicSurface {
        PublicSurface(shape: shape, paints: [.solid(Color(rgba: 0xFFFFFF1A))],
                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF24), .inset(0, 0, 0, 1, 0xFFFFFF1F)])
    }

    static func glassPill(shape: PublicShape = .capsule) -> PublicSurface {
        PublicSurface(shape: shape, paints: [.solid(Color(rgba: 0xFFFFFF12))],
                      shadows: [.inset(0, 0, 0, 1, 0xFFFFFF17)])
    }

    static let sheetGround = PublicPaint.vertical([(0x2E3034FF, 0), (0x232528FF, 0.5), (0x1A1B1EFF, 1)])

    func resolved(for sheetSurface: StationSheetSurface) -> PublicSurface {
        guard sheetSurface == .glass, let glassRole else { return self }
        switch glassRole {
        case .group:
            return Self.glassGroup(shape: Self.liftedShape(shape, minimum: PublicRadius.drawerGroup))
        case .tile:
            return Self.glassTile(shape: Self.liftedShape(shape, minimum: PublicRadius.drawerTile))
        case .well:
            return Self.glassWell(shape: shape)
        case .key:
            return Self.glassKey(shape: .capsule)
        case .pill:
            return Self.glassPill(shape: .capsule)
        }
    }

    private static func liftedShape(_ shape: PublicShape, minimum: CGFloat) -> PublicShape {
        switch shape {
        case .rounded(let radius): .continuous(max(radius, minimum))
        case .continuous(let radius): .continuous(max(radius, minimum))
        case .corners: shape
        }
    }

    private static let wellFrame: [PublicShadow] = [.inset(0, 2, 5, 0, 0x000000BF), .inset(0, 0, 0, 1, 0x00000099),
                                                    .outer(0, 1, 0, 0, 0xFFFFFF12)]
}

public struct StationHairline: View {
    private let leading: CGFloat
    @Environment(\.stationSheetSurface) private var sheetSurface

    public init(leading: CGFloat = 0) {
        self.leading = leading
    }

    public var body: some View {
        (sheetSurface == .glass ? PublicColor.glassHairline : PublicColor.hairline)
            .frame(height: 1)
            .padding(.leading, leading)
    }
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

@MainActor
final class PublicSurfaceRasterCache {
    static let shared = PublicSurfaceRasterCache()

    private let images = NSCache<KeyBox, CGImage>()
    private let countLimit: Int
    private let byteLimit = 24 * 1_024 * 1_024
    private let imageLimit = 4 * 1_024 * 1_024
    private var usages: [Key: Usage] = [:]
    private var totalBytes = 0
    private var clock: UInt64 = 0

    init(countLimit: Int = 96) {
        self.countLimit = countLimit
        images.countLimit = countLimit
        images.totalCostLimit = byteLimit
    }

    func image(for surface: PublicSurface, size: CGSize, scale: CGFloat,
               environment: EnvironmentValues) -> CGImage? {
        guard size.width > 0, size.height > 0, scale > 0,
              ceil(size.width * scale) * ceil(size.height * scale) * 4 <= CGFloat(imageLimit) else { return nil }

        let paints = surface.paints.map { paint -> PublicPaint in
            switch paint {
            case .solid(let color):
                PublicPaint.solid(Color(color.resolve(in: environment)))
            case .linear(let angle, let stops):
                .linear(angle: angle, stops: stops.map {
                    .init(color: Color($0.color.resolve(in: environment)), location: $0.location)
                })
            case .stripes(let angle, let color, let from, let to, let period):
                .stripes(angle: angle, color: Color(color.resolve(in: environment)), from: from, to: to, period: period)
            }
        }
        let shadows = surface.shadows.map { shadow in
            var resolved = shadow
            resolved.color = Color(shadow.color.resolve(in: environment))
            return resolved
        }
        let key = Key(size: size, scale: scale, shape: surface.shape, paints: paints, shadows: shadows)
        let box = KeyBox(key)
        clock += 1
        if let image = images.object(forKey: box) {
            usages[key]?.lastUse = clock
            return image
        }

        let image = StationPerf.withInterval("PublicSurface.rasterize") {
            let resolved = PublicSurface(shape: key.shape, paints: key.paints, shadows: key.shadows)
            let renderer = ImageRenderer(content: resolved.canvas.frame(width: size.width, height: size.height))
            renderer.scale = scale
            return renderer.cgImage
        }
        guard let image else { return nil }
        let bytes = image.bytesPerRow * image.height
        guard bytes <= imageLimit else { return image }

        if let evicted = usages.removeValue(forKey: key) { totalBytes -= evicted.bytes }
        while usages.count >= countLimit || totalBytes + bytes > byteLimit {
            guard let oldest = usages.min(by: { $0.value.lastUse < $1.value.lastUse }) else { break }
            usages.removeValue(forKey: oldest.key)
            totalBytes -= oldest.value.bytes
            images.removeObject(forKey: KeyBox(oldest.key))
        }
        usages[key] = Usage(bytes: bytes, lastUse: clock)
        totalBytes += bytes
        images.setObject(image, forKey: box, cost: bytes)
        return image
    }

    private nonisolated struct Key: Hashable {
        let size: CGSize
        let scale: CGFloat
        let shape: PublicShape
        let paints: [PublicPaint]
        let shadows: [PublicShadow]
    }

    private struct Usage {
        let bytes: Int
        var lastUse: UInt64
    }

    private nonisolated final class KeyBox: NSObject {
        let key: Key

        init(_ key: Key) { self.key = key }

        override var hash: Int { key.hashValue }

        override func isEqual(_ object: Any?) -> Bool {
            (object as? KeyBox)?.key == key
        }
    }
}
