import SwiftUI
import Synchronization

public struct BrushWordmark: View {
    nonisolated public enum Name: String, CaseIterable, Hashable, Sendable {
        case today, events, endgame, agents, pulls, codex, riduStation

        var title: String {
            switch self {
            case .today: "Today"
            case .events: "Events"
            case .endgame: "Endgame"
            case .agents: "Agents"
            case .pulls: "Pulls"
            case .codex: "Codex"
            case .riduStation: "Ridu Station"
            }
        }
    }

    public nonisolated static let height: CGFloat = 35.2

    private let name: Name

    public init(_ name: Name) {
        self.name = name
    }

    public var body: some View {
        ZStack {
            if let baked = Self.bakedImage(for: name) {
                Image(decorative: baked.image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(height: Self.height + baked.verticalBleed * 2)
                    .padding(.vertical, -baked.verticalBleed)
                    .padding(.horizontal, -baked.horizontalBleed)
            }
        }
        .frame(height: Self.height)
        .accessibilityElement()
        .accessibilityLabel(name.title)
        .accessibilityAddTraits(.isHeader)
    }

    struct BakedImage: Sendable {
        let image: CGImage
        let glyphRect: CGRect
        let horizontalBleed: CGFloat
        let verticalBleed: CGFloat
    }

    nonisolated final class LazyImageCache<Value: Sendable>: Sendable {
        private let storage = Mutex<[Name: Value]>([:])
        private let loader: @Sendable (Name) -> Value?

        init(loader: @escaping @Sendable (Name) -> Value?) {
            self.loader = loader
        }

        subscript(_ name: Name) -> Value? {
            if let cached = storage.withLock({ $0[name] }) { return cached }
            guard let built = loader(name) else { return nil }
            storage.withLock { $0[name] = built }
            return built
        }
    }

    nonisolated static let images = LazyImageCache<CGImage> { name in
        decodeSourceImage(name)
    }

    nonisolated static let bakedImages = LazyImageCache<BakedImage> { name in
        guard let source = images[name] else { return nil }
        return bakeEngravedWordmark(source)
    }

    static func bakedImage(for name: Name) -> BakedImage? {
        bakedImages[name]
    }

    nonisolated private static func decodeSourceImage(_ name: Name) -> CGImage? {
        guard let url = Bundle.module.url(forResource: name.rawValue, withExtension: "png", subdirectory: "Bundled/Wordmarks"),
              let provider = CGDataProvider(url: url as CFURL)
        else { return nil }
        return CGImage(pngDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    nonisolated private static func bakeEngravedWordmark(_ source: CGImage) -> BakedImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let pxPerPt = CGFloat(source.height) / Self.height
        let padX = Int(ceil(1.0 * pxPerPt))
        let padY = Int(ceil(2.5 * pxPerPt))
        let canvasWidth = source.width + padX * 2
        let canvasHeight = source.height + padY * 2
        let glyphRect = CGRect(x: padX, y: padY, width: source.width, height: source.height)

        guard let context = makeContext(width: canvasWidth, height: canvasHeight, colorSpace: colorSpace),
              let catchLight = CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.22]),
              let cavityTop = CGColor(colorSpace: colorSpace, components: [22 / 255, 23 / 255, 26 / 255, 1]),
              let cavityBottom = CGColor(colorSpace: colorSpace, components: [32 / 255, 34 / 255, 38 / 255, 1]),
              let rimShadow = CGColor(colorSpace: colorSpace, components: [8 / 255, 9 / 255, 10 / 255, 1]),
              let cavityGradient = CGGradient(
                  colorsSpace: colorSpace,
                  colors: [cavityTop, cavityBottom] as CFArray,
                  locations: [0, 1]
              )
        else { return nil }

        let bevelRect = glyphRect.offsetBy(dx: 0, dy: -1.0 * pxPerPt)
        context.saveGState()
        context.clip(to: bevelRect, mask: source)
        context.setFillColor(catchLight)
        context.fill(bevelRect)
        context.restoreGState()

        context.saveGState()
        context.clip(to: glyphRect, mask: source)
        context.drawLinearGradient(
            cavityGradient,
            start: CGPoint(x: glyphRect.midX, y: glyphRect.maxY),
            end: CGPoint(x: glyphRect.midX, y: glyphRect.minY),
            options: []
        )

        let maskMargin = Int(ceil(6.0 * pxPerPt))
        if let invertedMask = makeInvertedMask(
            source: source,
            canvasWidth: canvasWidth,
            canvasHeight: canvasHeight,
            glyphRect: glyphRect,
            margin: maskMargin,
            fillColor: rimShadow,
            colorSpace: colorSpace
        ) {
            let maskWidth = CGFloat(invertedMask.width)
            let maskHeight = CGFloat(invertedMask.height)
            let offscreenShift = maskWidth + CGFloat(canvasWidth)
            context.setShadow(
                offset: CGSize(width: -offscreenShift, height: -1.6 * pxPerPt),
                blur: 1.2 * pxPerPt,
                color: rimShadow
            )
            context.draw(
                invertedMask,
                in: CGRect(
                    x: offscreenShift - CGFloat(maskMargin),
                    y: -CGFloat(maskMargin),
                    width: maskWidth,
                    height: maskHeight
                )
            )
        }
        context.restoreGState()

        guard let baked = context.makeImage() else { return nil }
        return BakedImage(
            image: baked,
            glyphRect: glyphRect,
            horizontalBleed: CGFloat(padX) / pxPerPt,
            verticalBleed: CGFloat(padY) / pxPerPt
        )
    }

    nonisolated private static func makeInvertedMask(
        source: CGImage,
        canvasWidth: Int,
        canvasHeight: Int,
        glyphRect: CGRect,
        margin: Int,
        fillColor: CGColor,
        colorSpace: CGColorSpace
    ) -> CGImage? {
        let maskWidth = canvasWidth + margin * 2
        let maskHeight = canvasHeight + margin * 2
        guard let maskContext = makeContext(width: maskWidth, height: maskHeight, colorSpace: colorSpace) else {
            return nil
        }
        maskContext.setFillColor(fillColor)
        maskContext.fill(CGRect(x: 0, y: 0, width: maskWidth, height: maskHeight))
        maskContext.setBlendMode(.destinationOut)
        maskContext.draw(source, in: glyphRect.offsetBy(dx: CGFloat(margin), dy: CGFloat(margin)))
        return maskContext.makeImage()
    }

    nonisolated private static func makeContext(width: Int, height: Int, colorSpace: CGColorSpace) -> CGContext? {
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }
}
