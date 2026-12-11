import CoreGraphics
import Foundation
import SwiftUI

/// Places a boss cutout in an overhang frame: the frame's width times `scale`, centered, with the top `topCut` of the
/// drawn art cut away.
nonisolated public struct OverhangCrop: Hashable, Sendable {
    public static let topCut: CGFloat = 0.06

    public let scale: CGFloat

    public init(scale: CGFloat = 1) {
        self.scale = scale
    }

    public func place(image: CGSize, frame: CGSize) -> CGRect? {
        guard image.width > 0, image.height > 0, frame.width > 0, frame.height > 0, scale > 0 else { return nil }
        let width = frame.width * scale
        let height = width * image.height / image.width
        return CGRect(x: (frame.width - width) / 2, y: -Self.topCut * height, width: width, height: height)
    }

    public var cacheName: String { "overhang:\(scale)" }
}

/// An alpha ramp over art's visible rect, x and y running 0…1 across it: smoothstep in from the top and both sides,
/// and smoothstep out from `bottomFrom` to the foot.
nonisolated public struct PublicEdgeFade: Hashable, Sendable {
    public static let overhang = PublicEdgeFade(top: 0.20, sides: 0.16, bottomFrom: 0.5)

    public let top: CGFloat
    public let sides: CGFloat
    public let bottomFrom: CGFloat

    public init(top: CGFloat, sides: CGFloat, bottomFrom: CGFloat) {
        self.top = top
        self.sides = sides
        self.bottomFrom = bottomFrom
    }

    public func alpha(x: CGFloat, y: CGFloat) -> CGFloat {
        horizontal(x) * vertical(y)
    }

    var cacheName: String { "fade:\(top),\(sides),\(bottomFrom)" }

    func clipMask(width: Int, height: Int, visible: CGRect) -> CGImage? {
        let area = visible.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard width > 0, height > 0, !area.isNull, area.width > 0, area.height > 0 else { return nil }
        let columns = (0..<width).map { pixel in
            let x = (CGFloat(pixel) + 0.5 - area.minX) / area.width
            return (0...1).contains(x) ? horizontal(x) : 0
        }
        let rows = (0..<height).map { pixel in
            let y = (CGFloat(pixel) + 0.5 - area.minY) / area.height
            return (0...1).contains(y) ? vertical(y) : 0
        }
        var bytes = [UInt8](repeating: 0, count: width * height)
        for (row, rowAlpha) in rows.enumerated() where rowAlpha > 0 {
            for (column, columnAlpha) in columns.enumerated() where columnAlpha > 0 {
                bytes[row * width + column] = UInt8((rowAlpha * columnAlpha * 255).rounded())
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private func horizontal(_ x: CGFloat) -> CGFloat {
        Self.smoothstep(x / sides) * Self.smoothstep((1 - x) / sides)
    }

    private func vertical(_ y: CGFloat) -> CGFloat {
        Self.smoothstep(y / top) * (1 - Self.smoothstep((y - bottomFrom) / (1 - bottomFrom)))
    }

    private static func smoothstep(_ value: CGFloat) -> CGFloat {
        let t = value.isFinite ? min(1, max(0, value)) : (value > 0 ? 1 : 0)
        return t * t * (3 - 2 * t)
    }
}

/// Boss art the presenting page draws over an overhang drawer: a dark pool, a tinted glow and the cutout, its top
/// `rise` points above the sheet's top edge. It follows the sheet, fades in once the presented sheet lands, and fades
/// out as the art docks or the sheet leaves. Nothing draws at accessibility sizes.
public struct OverhangArt: View {
    public static let size = CGSize(width: 300, height: 272)
    nonisolated public static let rise: CGFloat = 140
    public static let trailing: CGFloat = 16
    static let glowSize = CGSize(width: 380, height: 320)
    static let glowOffset = CGSize(width: -50, height: -84)
    static let tintSize = CGSize(width: 258.4, height: 192)
    static let tintCenter = CGPoint(x: 197.6, y: 115.2)

    private let art: URL?
    private let tint: Color
    private let crop: OverhangCrop
    private let overhang: StationOverhang
    @State private var originY: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ art: URL?, tint: Color, crop: OverhangCrop = OverhangCrop(), overhang: StationOverhang) {
        self.art = art
        self.tint = tint
        self.crop = crop
        self.overhang = overhang
    }

    /// The art's top in a view whose global top is `originY`; nil when the page draws no art.
    nonisolated public static func artTop(_ overhang: StationOverhang, accessibility: Bool, originY: CGFloat) -> CGFloat? {
        guard !accessibility, let sheetTop = overhang.sheetTop else { return nil }
        return sheetTop - rise - originY
    }

    public var body: some View {
        Color.clear
            .overlay(alignment: .topTrailing) {
                if let top = Self.artTop(overhang, accessibility: typeSize.isAccessibilitySize, originY: originY) {
                    let shown = StationOverhang.shown(overhang.dock, reduceMotion: reduceMotion)
                    PublicFramedImage(art, framing: crop.cacheName, fade: .overhang, place: crop.place) { Color.clear }
                        .frame(width: Self.size.width, height: Self.size.height)
                        .background(alignment: .topLeading) { glow }
                        .opacity((1 - shown) * overhang.presence)
                        .transaction(value: shown) { if reduceMotion { $0.animation = PublicMotion.headFade } }
                        .transaction(value: overhang.landed == nil) { $0.animation = PublicMotion.headFade }
                        .offset(y: top)
                        .padding(.trailing, Self.trailing)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { originY = $0 }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var glow: some View {
        let ground = PublicColor.ground
        return ZStack(alignment: .topLeading) {
            Ellipse()
                .fill(EllipticalGradient(stops: [.init(color: ground.opacity(0.95), location: 0),
                                                 .init(color: ground.opacity(0.85), location: 0.45),
                                                 .init(color: ground.opacity(0), location: 1)],
                                         center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5))
                .frame(width: Self.glowSize.width, height: Self.glowSize.height)
            Ellipse()
                .fill(EllipticalGradient(stops: [.init(color: tint.opacity(0.55), location: 0),
                                                 .init(color: tint.opacity(0), location: 1)],
                                         center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5))
                .frame(width: Self.tintSize.width, height: Self.tintSize.height)
                .offset(x: Self.tintCenter.x - Self.tintSize.width / 2, y: Self.tintCenter.y - Self.tintSize.height / 2)
        }
        .frame(width: Self.glowSize.width, height: Self.glowSize.height, alignment: .topLeading)
        .offset(Self.glowOffset)
    }
}

/// The same boss art docked in an overhang drawer's card, under hero CRT glass. Its opacity follows the drawer's
/// `stationDock`.
public struct OverhangDockedArt: View {
    public static let size = CGSize(width: 282, height: 256)
    public static let radius: CGFloat = 36

    private let art: URL?
    private let crop: OverhangCrop
    private let size: CGSize
    private let radius: CGFloat
    @Environment(\.stationDock) private var dock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ art: URL?, crop: OverhangCrop = OverhangCrop(), size: CGSize = Self.size,
                radius: CGFloat = Self.radius) {
        self.art = art
        self.crop = crop
        self.size = size
        self.radius = radius
    }

    public var body: some View {
        let shown = StationOverhang.shown(dock, reduceMotion: reduceMotion)
        PublicFramedImage(art, framing: crop.cacheName, fade: .overhang, place: crop.place) { Color.clear }
            .frame(width: size.width, height: size.height)
            .crtGlass(radius: radius, depth: .hero)
            .opacity(shown)
            .transaction(value: shown) { if reduceMotion { $0.animation = PublicMotion.headFade } }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
