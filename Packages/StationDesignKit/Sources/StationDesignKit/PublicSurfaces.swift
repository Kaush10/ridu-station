import SwiftUI
#if os(iOS)
import Synchronization
import UIKit
#endif


public extension PublicSurface {
    fileprivate static let slabStops: [Gradient.Stop] = [
        .init(color: Color(rgba: 0x2C2E32FF), location: 0),
        .init(color: Color(rgba: 0x232528FF), location: 0.46),
        .init(color: Color(rgba: 0x1C1D20FF), location: 1),
    ]

    fileprivate static let slabPaints: [PublicPaint] = [.linear(angle: 180, stops: slabStops)]
    fileprivate static let slabShadows: [PublicShadow] = [
        .inset(0, 1, 0, 0, 0xFFFFFF33), .inset(0, 0, 0, 1, 0xFFFFFF14),
        .inset(0, -2, 3, 0, 0x00000059), .outer(0, 0, 0, 1, 0x000000FF),
        .outer(0, 16, 30, -12, 0x000000CC),
    ]
    fileprivate static let slabContactShadows: [PublicShadow] = [
        .inset(0, 1, 0, 0, 0xFFFFFF33), .inset(0, 0, 0, 1, 0xFFFFFF14),
        .inset(0, -2, 3, 0, 0x00000059), .outer(0, 0, 0, 1, 0x000000FF),
        .outer(0, 2, 3, 0, 0x000000B3), .outer(0, 6, 12, 0, 0x00000080),
        .outer(0, 16, 30, -12, 0x000000CC),
    ]
    fileprivate static let recessPaints: [PublicPaint] = [.vertical([(0x121315FF, 0), (0x17181BFF, 1)])]
    fileprivate static let instrumentWellPaints: [PublicPaint] = [.vertical([(0x0B0C0EFF, 0), (0x101113FF, 1)])]
    fileprivate static let metalKeyPaints: [PublicPaint] = [.vertical([(0x3A3D42FF, 0), (0x26282CFF, 0.55), (0x1D1F22FF, 1)])]
    fileprivate static let metalKeyShadows: [PublicShadow] = [
        .inset(0, 1, 0, 0, 0xFFFFFF2E), .inset(0, 0, 0, 1, 0xFFFFFF1A),
        .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 4, 10, 0, 0x0000008C),
    ]
    fileprivate static let litKeyPaints: [PublicPaint] = [.vertical([(0xFFFFFFFF, 0), (0xECEEF0FF, 0.55), (0xD4D7DBFF, 1)])]
    fileprivate static let litKeyShadows: [PublicShadow] = [
        .inset(0, 1, 0, 0, 0xFFFFFFFF), .inset(0, -2, 0, 0, 0x00000024),
        .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 0, 16, 0, 0xFFFFFF29),
        .outer(0, 4, 10, 0, 0x00000099),
    ]
    fileprivate static let glassGroupPaints: [PublicPaint] = [.solid(Color(rgba: 0xFFFFFF0D))]
    fileprivate static let glassGroupShadows: [PublicShadow] = [.inset(0, 0, 0, 1, 0xFFFFFF12)]
    fileprivate static let glassTilePaints: [PublicPaint] = [.solid(Color(rgba: 0xFFFFFF0F))]
    fileprivate static let glassTileShadows: [PublicShadow] = [.inset(0, 1, 0, 0, 0xFFFFFF1F), .inset(0, 0, 0, 1, 0xFFFFFF14)]
    fileprivate static let glassWellPaints: [PublicPaint] = [.solid(Color(rgba: 0x00000033))]
    fileprivate static let glassKeyPaints: [PublicPaint] = [.solid(Color(rgba: 0xFFFFFF1A))]
    fileprivate static let glassKeyShadows: [PublicShadow] = [.inset(0, 1, 0, 0, 0xFFFFFF24), .inset(0, 0, 0, 1, 0xFFFFFF1F)]
    fileprivate static let glassPillPaints: [PublicPaint] = [.solid(Color(rgba: 0xFFFFFF12))]
    fileprivate static let glassPillShadows: [PublicShadow] = [.inset(0, 0, 0, 1, 0xFFFFFF17)]

    /// `contact` adds the two close drop shadows a deck's cover casts on the tabs tucked under it (05.1).
    static func slab(shape: PublicShape = .continuous(PublicRadius.slab), contact: Bool = false) -> PublicSurface {
        PublicSurface(shape: shape,
                      paints: slabPaints,
                      shadows: contact ? slabContactShadows : slabShadows,
                      glassRole: .tile)
    }

    /// The LCD's glass: the head's readout and every well that reads like it.
    static let lcdReadout = PublicSurface(
        shape: .rounded(PublicRadius.lcd), paints: [.solid(PublicColor.lcdGlass)],
        shadows: [.inset(0, 2, 2, 0, 0x000000E6), .inset(0, 0, 0, 1, 0xFFFFFF0D), .outer(0, 1, 0, 0, 0xFFFFFF12)])

    static func well(radius: CGFloat = PublicRadius.well) -> PublicSurface {
        recess(.rounded(radius), glass: .well)
    }

    static func drawerGroup(radius: CGFloat = PublicRadius.instrument) -> PublicSurface {
        recess(.rounded(radius), glass: .group)
    }

    static func drawerTile(radius: CGFloat = PublicRadius.instrument) -> PublicSurface {
        recess(.rounded(radius), glass: .tile)
    }

    static func drawerPill() -> PublicSurface {
        recess(.capsule, glass: .pill)
    }

    /// The one recessed face. `glass` is what it becomes on a glass sheet.
    private static func recess(_ shape: PublicShape, glass: PublicGlassRole) -> PublicSurface {
        PublicSurface(shape: shape, paints: recessPaints, shadows: wellFrame, glassRole: glass)
    }

    static func instrumentWell(radius: CGFloat = PublicRadius.instrument) -> PublicSurface {
        PublicSurface(shape: .rounded(radius), paints: instrumentWellPaints, shadows: wellFrame)
    }

    static let head = PublicSurface(shape: .corners(0, 0, PublicRadius.head, PublicRadius.head),
                                    paints: [.vertical([(0x2C2E32FF, 0), (0x25272BFF, 0.42), (0x1C1D20FF, 1)])],
                                    shadows: [.inset(0, -1, 0, 0, 0xFFFFFF29), .inset(0, -4, 6, 0, 0x00000066),
                                              .outer(0, 1, 0, 0, 0x000000FF), .outer(0, 22, 40, -12, 0x000000D9)])

    static func metalKey(shape: PublicShape = .capsule) -> PublicSurface {
        PublicSurface(shape: shape, paints: metalKeyPaints, shadows: metalKeyShadows, glassRole: .key)
    }

    static func litKey(shape: PublicShape = .capsule) -> PublicSurface {
        PublicSurface(shape: shape, paints: litKeyPaints, shadows: litKeyShadows)
    }

    static func glassGroup(shape: PublicShape = .continuous(PublicRadius.drawerGroup)) -> PublicSurface {
        PublicSurface(shape: shape, paints: glassGroupPaints, shadows: glassGroupShadows)
    }

    static func glassTile(shape: PublicShape = .continuous(PublicRadius.drawerTile)) -> PublicSurface {
        PublicSurface(shape: shape, paints: glassTilePaints, shadows: glassTileShadows)
    }

    static func glassWell(shape: PublicShape = .rounded(PublicRadius.drawerTile)) -> PublicSurface {
        PublicSurface(shape: shape, paints: glassWellPaints, shadows: glassGroupShadows)
    }

    static func glassKey(shape: PublicShape = .capsule) -> PublicSurface {
        PublicSurface(shape: shape, paints: glassKeyPaints, shadows: glassKeyShadows)
    }

    static func glassPill(shape: PublicShape = .capsule) -> PublicSurface {
        PublicSurface(shape: shape, paints: glassPillPaints, shadows: glassPillShadows)
    }

    static let sheetGroundStops: [Gradient.Stop] = [
        .init(color: Color(rgba: 0x2E3034FF), location: 0),
        .init(color: Color(rgba: 0x232528FF), location: 0.5),
        .init(color: Color(rgba: 0x1A1B1EFF), location: 1),
    ]
    static let sheetGround = PublicPaint.linear(angle: 180, stops: sheetGroundStops)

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
    @Environment(\.stationSheetSurface) private var sheetSurface

    public init(padding: EdgeInsets = EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16),
                @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        let padded = content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
        if sheetSurface == .glass {
            padded.publicSurface(.slab())
        } else {
            padded.background { PublicSlabBacking(cornerRadius: PublicRadius.slab).equatable() }
        }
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

/// A surface for a box whose size animates. `publicSurface` rasters at the box's laid-out size, so a box that morphs
/// shows its final outline from the first frame while its content is still moving. This one paints the fill as a live
/// shape and stretches nine-slice shadow bitmaps by their caps, so every frame of the morph carries the bevel and
/// shadows at the size drawn. Stripes and glint fall back to the raster.
public struct PublicMorphSurface: View, Equatable {
    /// Which of the surface's layers to draw. A box whose content should slide under its bevel draws `base` behind the
    /// content and `bevel` over it.
    nonisolated public enum Layers: Hashable, Sendable {
        case all, base, bevel
    }

    private let surface: PublicSurface
    private let layers: Layers
    private let outer: PublicSurface
    private let inner: PublicSurface
    private let hasFills: Bool
    #if os(iOS)
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    #endif
    @State private var size: CGSize?

    public nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.surface == rhs.surface && lhs.layers == rhs.layers
    }

    static func supportsNineSlice(_ surface: PublicSurface) -> Bool {
        fills(surface.paints) != nil
    }

    public init(_ surface: PublicSurface, layers: Layers = .all) {
        self.surface = surface
        self.layers = layers
        self.outer = PublicSurface(shape: surface.shape, paints: [], shadows: surface.shadows.filter { !$0.inset })
        self.inner = PublicSurface(shape: surface.shape, paints: [], shadows: surface.shadows.filter(\.inset))
        self.hasFills = Self.fills(surface.paints) != nil
    }

    public var body: some View {
        #if os(iOS)
        if hasFills, let fills = Self.fills(surface.paints) {
            let radius = surface.shape.largestRadius
            let scale = displayScale
            ZStack {
                if layers != .bevel {
                    stretched(outer, radius: radius, scale: scale)
                    ForEach(fills.indices, id: \.self) { index in
                        PublicShapeOutline(shape: surface.shape).fill(fills[index])
                    }
                }
                if layers != .base {
                    stretched(inner, radius: radius, scale: scale)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        } else if layers != .bevel {
            surface
        }
        #else
        if layers != .bevel {
            surface
        }
        #endif
    }

    #if os(iOS)
    @ViewBuilder private func stretched(_ layer: PublicSurface, radius: CGFloat, scale: CGFloat) -> some View {
        if !layer.shadows.isEmpty, let size {
            // A sample far larger than any cap comes back at its nine-slice size, so a morph reuses one raster. An
            // axis too short to hold the caps is drawn at its own length instead, or the caps would overflow the box.
            let fit = min(radius, min(size.width, size.height) / 2)
            let far: CGFloat = 4_096
            let nineSlice = PublicSlabBacking.RasterLayer(surface: layer, size: CGSize(width: far, height: far),
                                                          radius: fit, scale: scale).size
            let sample = CGSize(width: size.width + 2 * layer.outset > nineSlice.width ? far : size.width,
                                height: size.height + 2 * layer.outset > nineSlice.height ? far : size.height)
            let slice = PublicSlabBacking.RasterLayer(surface: layer, size: sample, radius: fit, scale: scale)
            if let image = PublicSurfaceRasterCache.shared.image(for: slice.surface, size: slice.size, scale: scale,
                                                                 colorScheme: colorScheme, contrast: colorSchemeContrast) {
                Image(decorative: image, scale: scale)
                    .resizable(capInsets: slice.caps)
                    .padding(-layer.outset)
            } else {
                layer
            }
        }
    }
    #endif

    /// The paints as shape styles, or nil when one can only be drawn by the raster.
    private static func fills(_ paints: [PublicPaint]) -> [AnyShapeStyle]? {
        var styles: [AnyShapeStyle] = []
        for paint in paints {
            switch paint {
            case .solid(let color):
                styles.append(AnyShapeStyle(color))
            case .linear(let angle, let stops):
                // CSS angles: 0 runs up, 90 right, 180 down.
                let radians = angle * .pi / 180
                let dx = sin(radians) / 2, dy = -cos(radians) / 2
                styles.append(AnyShapeStyle(LinearGradient(stops: stops,
                                                           startPoint: UnitPoint(x: 0.5 - dx, y: 0.5 - dy),
                                                           endPoint: UnitPoint(x: 0.5 + dx, y: 0.5 + dy))))
            case .stripes, .glint:
                return nil
            }
        }
        return styles
    }
}

/// A `PublicShape` as a SwiftUI shape, so it follows its frame through an animation.
nonisolated public struct PublicShapeOutline: Shape {
    public let shape: PublicShape

    public init(shape: PublicShape) {
        self.shape = shape
    }

    public func path(in rect: CGRect) -> Path {
        shape.path(in: rect)
    }
}

extension PublicShape {
    /// The largest corner radius, which sets how far a nine-slice cap must reach.
    var largestRadius: CGFloat {
        switch self {
        case .rounded(let radius), .continuous(let radius):
            radius.isFinite ? max(0, min(radius, 64)) : 0
        case .corners(let a, let b, let c, let d):
            [a, b, c, d].compactMap { $0.isFinite ? max(0, $0) : nil }.max() ?? 0
        }
    }
}

/// A tall slab with a native gradient and stretchable shadow bitmaps at the display's scale.
public struct PublicSlabBacking: View, Equatable {
    private let cornerRadius: CGFloat
    private let contact: Bool
    #if os(iOS)
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    #endif

    public init(cornerRadius: CGFloat, contact: Bool = false) {
        self.cornerRadius = cornerRadius
        self.contact = contact
    }

    nonisolated public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.cornerRadius == rhs.cornerRadius && lhs.contact == rhs.contact
    }

    public var body: some View {
        #if os(iOS)
        GeometryReader { box in
            raster(in: box.size, scale: displayScale, colorScheme: colorScheme, contrast: colorSchemeContrast)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        #else
        PublicSurface.slab(shape: .continuous(cornerRadius), contact: contact).equatable()
        #endif
    }

    struct RasterLayer {
        let surface: PublicSurface
        let size: CGSize
        let caps: EdgeInsets

        init(surface: PublicSurface, size: CGSize, radius: CGFloat, scale: CGFloat) {
            self.surface = surface
            let safeScale = scale.isFinite && scale > 0 ? scale : 1
            let safeRadius = radius.isFinite ? max(0, radius) : 0
            let outset = surface.outset
            // Leave the continuous corners and the entire blur falloff in the unstretched edges.
            let reach = surface.shadows.compactMap { shadow -> CGFloat? in
                let value = max(abs(shadow.x), abs(shadow.y)) + max(0, shadow.spread) + 1.5 * shadow.blur
                return value.isFinite ? max(0, value) : nil
            }.max() ?? 0
            let rawCap = ceil((2 * safeRadius + outset + reach) * safeScale) / safeScale
            let cap = rawCap.isFinite ? max(0, rawCap) : 0
            let rawSample = 2 * cap + 1 / safeScale
            let sample = rawSample.isFinite ? rawSample : 1
            let safeWidth = size.width.isNaN ? 0 : max(0, size.width)
            let safeHeight = size.height.isNaN ? 0 : max(0, size.height)
            let width = safeWidth + 2 * outset, height = safeHeight + 2 * outset
            let horizontal = width > sample ? cap : 0
            let vertical = height > sample ? cap : 0
            let finalWidth = min(width, sample), finalHeight = min(height, sample)
            self.size = CGSize(width: finalWidth.isFinite ? finalWidth : 0,
                               height: finalHeight.isFinite ? finalHeight : 0)
            caps = EdgeInsets(top: vertical, leading: horizontal, bottom: vertical, trailing: horizontal)
        }

        /// Horizontal-only nine-slice for fixed-height full-width surfaces (such as the Top Drawer foot shadow).
        /// Uses true horizontal blur reach (`abs(x)`) and circular corner radius so 3× wide screens stay under the
        /// raster cache image limit with pixel-exact corners and blur falloff.
        static func horizontalSlice(surface: PublicSurface, size: CGSize, radius: CGFloat) -> RasterLayer {
            let outset = surface.outset
            // 1.85 * blur (= 3.7 sigma) pushes the Gaussian tail below 1/255 while keeping 3x wide slabs under 4 MB.
            let reachX = surface.shadows.map {
                abs($0.x) + max(0, $0.spread) + 1.85 * $0.blur
            }.max() ?? 0
            let cap = ceil(max(0, radius) + outset + reachX)
            let sampleWidth = 2 * cap + 1
            let width = max(0, size.width) + 2 * outset
            let height = max(0, size.height) + 2 * outset
            let horizontal = width > sampleWidth ? cap : 0
            return RasterLayer(
                surface: surface,
                size: CGSize(width: min(width, sampleWidth), height: height),
                caps: EdgeInsets(top: 0, leading: horizontal, bottom: 0, trailing: horizontal)
            )
        }

        private init(surface: PublicSurface, size: CGSize, caps: EdgeInsets) {
            self.surface = surface
            self.size = size
            self.caps = caps
        }
    }

    private static let defaultSlabSplit: (outer: PublicSurface, inner: PublicSurface) = splitSlab(radius: PublicRadius.slab, contact: false)
    private static let defaultContactSlabSplit: (outer: PublicSurface, inner: PublicSurface) = splitSlab(radius: PublicRadius.slab, contact: true)

    private static func splitSlab(radius: CGFloat, contact: Bool) -> (outer: PublicSurface, inner: PublicSurface) {
        let slab = PublicSurface.slab(shape: .continuous(radius), contact: contact)
        return (
            PublicSurface(shape: slab.shape, paints: [], shadows: slab.shadows.filter { !$0.inset }),
            PublicSurface(shape: slab.shape, paints: [], shadows: slab.shadows.filter(\.inset))
        )
    }

    func rasterLayers(in size: CGSize, scale: CGFloat) -> (outer: RasterLayer, inner: RasterLayer) {
        let split: (outer: PublicSurface, inner: PublicSurface) = if cornerRadius == PublicRadius.slab {
            contact ? Self.defaultContactSlabSplit : Self.defaultSlabSplit
        } else {
            Self.splitSlab(radius: cornerRadius, contact: contact)
        }
        return (RasterLayer(surface: split.outer, size: size, radius: cornerRadius, scale: scale),
                RasterLayer(surface: split.inner, size: size, radius: cornerRadius, scale: scale))
    }

    func raster(in size: CGSize, scale: CGFloat, colorScheme: ColorScheme, contrast: ColorSchemeContrast) -> some View {
        @ViewBuilder func shadow(_ layer: RasterLayer) -> some View {
            if let image = PublicSurfaceRasterCache.shared.image(for: layer.surface, size: layer.size, scale: scale,
                                                                 colorScheme: colorScheme, contrast: contrast) {
                let margin = 2 * layer.surface.outset
                Image(decorative: image, scale: scale)
                    .resizable(capInsets: layer.caps)
                    .frame(width: size.width + margin, height: size.height + margin)
                    .frame(width: size.width, height: size.height)
            } else {
                layer.surface.canvas.padding(-layer.surface.outset)
            }
        }
        let layers = rasterLayers(in: size, scale: scale)
        return ZStack {
            shadow(layers.outer)
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(LinearGradient(stops: PublicSurface.slabStops, startPoint: .top, endPoint: .bottom))
            shadow(layers.inner)
        }
    }
}

@MainActor
final class PublicSurfaceRasterCache {
    static let shared = PublicSurfaceRasterCache()

    private static let directSlots = 128
    private static let directMask: UInt64 = 127
    private let countLimit: Int
    private let byteLimit = 24 * 1_024 * 1_024
    private let imageLimit = 4 * 1_024 * 1_024
    private var entriesByKey: [Key: CacheEntry] = [:]
    private var fastKeys: [FastKey: CacheEntry] = [:]
    private var pointerKeys: [PointerKey: CacheEntry] = [:]
    private var directKeys = Array(repeating: PointerKey.empty, count: directSlots)
    private var directEntries = Array<CacheEntry?>(repeating: nil, count: directSlots)
    private var totalBytes = 0
    private var clock: UInt64 = 0
    private(set) var counts = StationPerf.SurfaceCacheCounts()
    #if os(iOS)
    nonisolated private let memoryWarningToken = Mutex<(any NSObjectProtocol)?>(nil)
    #endif

    init(countLimit: Int = 96) {
        self.countLimit = countLimit
        #if os(iOS)
        installMemoryWarningObserver()
        #endif
    }

    #if os(iOS)
    nonisolated private func installMemoryWarningObserver() {
        memoryWarningToken.withLock { current in
            current = NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.clear() }
            }
        }
    }
    #endif

    deinit {
        #if os(iOS)
        memoryWarningToken.withLock { current in
            if let token = current {
                NotificationCenter.default.removeObserver(token)
                current = nil
            }
        }
        #endif
    }

    private func clear() {
        entriesByKey.removeAll(keepingCapacity: false)
        fastKeys.removeAll(keepingCapacity: false)
        pointerKeys.removeAll(keepingCapacity: false)
        for i in 0..<Self.directSlots { directEntries[i] = nil }
        totalBytes = 0
    }

    nonisolated static func validatedByteCount(bytesPerRow: Int, height: Int, limit: Int) -> Int? {
        guard bytesPerRow >= 0, height >= 0, limit >= 0 else { return nil }
        let (bytes, overflow) = bytesPerRow.multipliedReportingOverflow(by: height)
        guard !overflow, bytes <= limit else { return nil }
        return bytes
    }

    func image(for surface: PublicSurface, size: CGSize, scale: CGFloat,
               colorScheme: ColorScheme, contrast: ColorSchemeContrast) -> CGImage? {
        image(for: surface, size: size, scale: scale, colorScheme: colorScheme, contrast: contrast,
              environment: nil)
    }

    func image(for surface: PublicSurface, size: CGSize, scale: CGFloat,
               environment: EnvironmentValues) -> CGImage? {
        image(for: surface, size: size, scale: scale, colorScheme: environment.colorScheme,
              contrast: environment.colorSchemeContrast, environment: environment)
    }

    private func image(for surface: PublicSurface, size: CGSize, scale: CGFloat,
                       colorScheme: ColorScheme, contrast: ColorSchemeContrast,
                       environment suppliedEnvironment: EnvironmentValues?) -> CGImage? {
        let pointerKey = PointerKey(size: size, scale: scale, colorScheme: colorScheme,
                                    contrast: contrast, shape: surface.shape,
                                    paints: surface.paints, shadows: surface.shadows)
        let directSlot = Int(pointerKey.fastHash & Self.directMask)
        if let entry = directEntries[directSlot], directKeys[directSlot] == pointerKey {
            clock &+= 1
            counts.hits += 1
            entry.lastUse = clock
            return entry.image
        }
        if let entry = pointerKeys[pointerKey] {
            directKeys[directSlot] = pointerKey
            directEntries[directSlot] = entry
            clock &+= 1
            counts.hits += 1
            entry.lastUse = clock
            return entry.image
        }

        guard size.width.isFinite, size.height.isFinite, scale.isFinite,
              size.width > 0, size.height > 0, scale > 0 else { return nil }

        let fastKey = FastKey(size: size, scale: scale, colorScheme: colorScheme,
                              contrast: contrast, shape: surface.shape,
                              paints: surface.paints, shadows: surface.shadows)
        if let entry = fastKeys[fastKey] {
            clock &+= 1
            counts.hits += 1
            entry.lastUse = clock
            return entry.image
        }

        let rowBytes = ceil(size.width * scale * 4 / 64) * 64
        let estimatedBytes = rowBytes * ceil(size.height * scale)
        guard estimatedBytes.isFinite, estimatedBytes <= CGFloat(imageLimit) else {
            counts.oversizedFallbacks += 1
            return nil
        }

        clock &+= 1

        let environment: EnvironmentValues
        if let suppliedEnvironment {
            environment = suppliedEnvironment
        } else {
            var constructed = EnvironmentValues()
            constructed.displayScale = scale
            constructed.colorScheme = colorScheme
            environment = constructed
        }

        #if os(iOS)
        let traits: UITraitCollection? = suppliedEnvironment == nil ? UITraitCollection { mutable in
            mutable.userInterfaceStyle = colorScheme == .dark ? .dark : .light
            mutable.accessibilityContrast = contrast == .increased ? .high : .normal
            mutable.displayScale = scale
        } : nil
        #endif

        let resolveColor: (Color) -> Color = { color in
            #if os(iOS)
            if let traits {
                return Color(Color(uiColor: UIColor(color).resolvedColor(with: traits)).resolve(in: environment))
            }
            #endif
            return Color(color.resolve(in: environment))
        }

        let paints = surface.paints.map { paint -> PublicPaint in
            switch paint {
            case .solid(let color):
                PublicPaint.solid(resolveColor(color))
            case .linear(let angle, let stops):
                .linear(angle: angle, stops: stops.map {
                    .init(color: resolveColor($0.color), location: $0.location)
                })
            case .stripes(let angle, let color, let from, let to, let period):
                .stripes(angle: angle, color: resolveColor(color), from: from, to: to, period: period)
            case .glint:
                .glint
            }
        }
        let shadows = surface.shadows.map { shadow in
            var resolved = shadow
            resolved.color = resolveColor(shadow.color)
            return resolved
        }
        let key = Key(size: size, scale: scale, shape: surface.shape, paints: paints, shadows: shadows)
        let indexablePointer: PointerKey? = Self.hasNoNaN(surface) ? pointerKey : nil
        if let entry = entriesByKey[key] {
            counts.hits += 1
            entry.lastUse = clock
            // Keep room for both contrast levels in each color scheme.
            if entry.aliases.count == 4 {
                let oldest = entry.aliases.removeFirst()
                if fastKeys[oldest.fast] === entry {
                    fastKeys.removeValue(forKey: oldest.fast)
                }
                if let ptr = oldest.pointer, pointerKeys[ptr] === entry {
                    pointerKeys.removeValue(forKey: ptr)
                    let slot = Int(ptr.fastHash & Self.directMask)
                    if directEntries[slot] === entry { directEntries[slot] = nil }
                }
            }
            fastKeys[fastKey] = entry
            if let indexablePointer {
                pointerKeys[indexablePointer] = entry
                let slot = Int(indexablePointer.fastHash & Self.directMask)
                directKeys[slot] = indexablePointer
                directEntries[slot] = entry
            }
            entry.aliases.append(Alias(fast: fastKey, pointer: indexablePointer))
            return entry.image
        }

        counts.misses += 1
        let image = StationPerf.withInterval("PublicSurface.rasterize") {
            let resolved = PublicSurface(shape: key.shape, paints: key.paints, shadows: key.shadows)
            let renderer = ImageRenderer(content: resolved.canvas.frame(width: size.width, height: size.height))
            renderer.scale = scale
            return renderer.cgImage
        }
        guard let image else { return nil }
        guard let bytes = Self.validatedByteCount(bytesPerRow: image.bytesPerRow, height: image.height, limit: imageLimit) else {
            counts.oversizedFallbacks += 1
            return nil
        }

        while entriesByKey.count >= countLimit || totalBytes + bytes > byteLimit {
            guard let oldest = entriesByKey.values.min(by: { $0.lastUse < $1.lastUse }) else { break }
            evict(oldest)
        }
        let entry = CacheEntry(key: key, image: image, bytes: bytes, lastUse: clock,
                               aliases: [Alias(fast: fastKey, pointer: indexablePointer)])
        entriesByKey[key] = entry
        fastKeys[fastKey] = entry
        if let indexablePointer {
            pointerKeys[indexablePointer] = entry
            let slot = Int(indexablePointer.fastHash & Self.directMask)
            directKeys[slot] = indexablePointer
            directEntries[slot] = entry
        }
        totalBytes += bytes
        return image
    }

    private func evict(_ entry: CacheEntry) {
        if entriesByKey[entry.key] === entry {
            entriesByKey.removeValue(forKey: entry.key)
            totalBytes -= entry.bytes
        }
        for alias in entry.aliases {
            if fastKeys[alias.fast] === entry {
                fastKeys.removeValue(forKey: alias.fast)
            }
            if let ptr = alias.pointer, pointerKeys[ptr] === entry {
                pointerKeys.removeValue(forKey: ptr)
                let slot = Int(ptr.fastHash & Self.directMask)
                if directEntries[slot] === entry { directEntries[slot] = nil }
            }
        }
    }

    private static func hasNoNaN(_ surface: PublicSurface) -> Bool {
        switch surface.shape {
        case .rounded(let r), .continuous(let r):
            if r.isNaN { return false }
        case .corners(let a, let b, let c, let d):
            if a.isNaN || b.isNaN || c.isNaN || d.isNaN { return false }
        }
        for paint in surface.paints {
            switch paint {
            case .solid, .glint:
                break
            case .linear(let angle, let stops):
                if angle.isNaN { return false }
                for stop in stops where stop.location.isNaN { return false }
            case .stripes(let angle, _, let from, let to, let period):
                if angle.isNaN || from.isNaN || to.isNaN || period.isNaN { return false }
            }
        }
        for shadow in surface.shadows {
            if shadow.x.isNaN || shadow.y.isNaN || shadow.blur.isNaN || shadow.spread.isNaN { return false }
        }
        return true
    }

    private nonisolated struct PointerKey: Hashable {
        let wBits: UInt64
        let hBits: UInt64
        let sBits: UInt64
        let meta: UInt64
        let r0: UInt64
        let r1: UInt64
        let r2: UInt64
        let r3: UInt64
        let paintsBase: UInt
        let shadowsBase: UInt
        let fastHash: UInt64

        static let empty = PointerKey()

        private init() {
            wBits = 0; hBits = 0; sBits = 0; meta = 0
            r0 = 0; r1 = 0; r2 = 0; r3 = 0
            paintsBase = 0; shadowsBase = 0; fastHash = 0
        }

        @inline(__always)
        private static func canonBits(_ value: CGFloat) -> UInt64 {
            value == 0 ? 0 : UInt64(value.bitPattern)
        }

        @inline(__always)
        init(size: CGSize, scale: CGFloat, colorScheme: ColorScheme, contrast: ColorSchemeContrast,
             shape: PublicShape, paints: [PublicPaint], shadows: [PublicShadow]) {
            let w = UInt64(size.width.bitPattern)
            let h = UInt64(size.height.bitPattern)
            let s = UInt64(scale.bitPattern)
            let shapeTag: UInt64
            let cr0: UInt64, cr1: UInt64, cr2: UInt64, cr3: UInt64
            switch shape {
            case .rounded(let r):
                shapeTag = 0
                cr0 = Self.canonBits(r); cr1 = 0; cr2 = 0; cr3 = 0
            case .continuous(let r):
                shapeTag = 1
                cr0 = Self.canonBits(r); cr1 = 0; cr2 = 0; cr3 = 0
            case .corners(let a, let b, let c, let d):
                shapeTag = 2
                cr0 = Self.canonBits(a); cr1 = Self.canonBits(b)
                cr2 = Self.canonBits(c); cr3 = Self.canonBits(d)
            }
            let schemeBit: UInt64 = colorScheme == .dark ? 1 : 0
            let contrastBit: UInt64 = contrast == .increased ? 2 : 0
            let packed = schemeBit | contrastBit | (shapeTag &<< 2)
                | (UInt64(paints.count & 0x0FFF_FFFF) &<< 4)
                | (UInt64(shadows.count & 0xFFFF_FFFF) &<< 32)
            let pBase = paints.isEmpty ? 0 : paints.withUnsafeBufferPointer { UInt(bitPattern: $0.baseAddress) }
            let sBase = shadows.isEmpty ? 0 : shadows.withUnsafeBufferPointer { UInt(bitPattern: $0.baseAddress) }
            self.wBits = w
            self.hBits = h
            self.sBits = s
            self.meta = packed
            self.r0 = cr0; self.r1 = cr1; self.r2 = cr2; self.r3 = cr3
            self.paintsBase = pBase
            self.shadowsBase = sBase
            var mix = (w &* 0x9E37_79B9_7F4A_7C15)
                ^ (h &* 0xBF58_476D_1CE4_E5B9)
                ^ (s &* 0x94D0_49BB_1331_11EB)
                ^ packed
                ^ (UInt64(pBase) &* 0x9E37_79B9_7F4A_7C15)
                ^ (UInt64(sBase) &* 0xBF58_476D_1CE4_E5B9)
                ^ (cr0 &* 0x94D0_49BB_1331_11EB)
                ^ cr1 ^ (cr2 &* 31) ^ (cr3 &* 131)
            mix ^= mix &>> 33
            mix &*= 0xFF51_AFD7_ED55_8CCD
            mix ^= mix &>> 33
            self.fastHash = mix
        }

        @inline(__always)
        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.fastHash == rhs.fastHash
                && lhs.paintsBase == rhs.paintsBase
                && lhs.shadowsBase == rhs.shadowsBase
                && lhs.wBits == rhs.wBits
                && lhs.hBits == rhs.hBits
                && lhs.meta == rhs.meta
                && lhs.r0 == rhs.r0
                && lhs.sBits == rhs.sBits
                && lhs.r1 == rhs.r1
                && lhs.r2 == rhs.r2
                && lhs.r3 == rhs.r3
        }

        @inline(__always)
        func hash(into hasher: inout Hasher) {
            hasher.combine(fastHash)
        }
    }

    private nonisolated struct Alias {
        let fast: FastKey
        let pointer: PointerKey?
    }

    private nonisolated struct FastKey: Hashable {
        let size: CGSize
        let scale: CGFloat
        let colorScheme: ColorScheme
        let contrast: ColorSchemeContrast
        let shape: PublicShape
        let paints: [PublicPaint]
        let shadows: [PublicShadow]
    }

    private nonisolated struct Key: Hashable {
        let size: CGSize
        let scale: CGFloat
        let shape: PublicShape
        let paints: [PublicPaint]
        let shadows: [PublicShadow]
    }

    private final class CacheEntry {
        let key: Key
        let image: CGImage
        let bytes: Int
        var lastUse: UInt64
        var aliases: [Alias]

        init(key: Key, image: CGImage, bytes: Int, lastUse: UInt64, aliases: [Alias]) {
            self.key = key
            self.image = image
            self.bytes = bytes
            self.lastUse = lastUse
            self.aliases = aliases
        }
    }
}
