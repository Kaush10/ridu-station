import StationDesignKit
import SwiftUI

public struct BrushWordmark: View {
    nonisolated public enum Name: String, CaseIterable, Hashable, Sendable {
        case today, events, endgame, agents, pulls, codex

        var title: String {
            switch self {
            case .today: "Today"
            case .events: "Events"
            case .endgame: "Endgame"
            case .agents: "Agents"
            case .pulls: "Pulls"
            case .codex: "Codex"
            }
        }
    }

    /// Engraved is the brand face. White is the flat face the Agents and Codex heads wear open (Paper 03.2, 03.3, 03.6, 03.7).
    public enum Finish: Sendable {
        case engraved, white
    }

    public static let height: CGFloat = 35.2
    static let whiteHeight: CGFloat = 31

    private let name: Name
    private let finish: Finish

    public init(_ name: Name, finish: Finish = .engraved) {
        self.name = name
        self.finish = finish
    }

    public var body: some View {
        ZStack {
            switch finish {
            case .engraved:
                if let baked = Self.bakedImages[name] {
                    Image(decorative: baked.image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(height: Self.height + baked.verticalBleed * 2)
                        .padding(.vertical, -baked.verticalBleed)
                        .padding(.horizontal, -baked.horizontalBleed)
                }
            case .white:
                if let source = Self.images[name] {
                    Image(decorative: source, scale: 1)
                        .renderingMode(.template)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(height: Self.whiteHeight)
                        .foregroundStyle(PublicColor.white)
                }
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

    static let images: [Name: CGImage] = Name.allCases.reduce(into: [:]) { images, name in
        guard let image = decodeSourceImage(name) else { return }
        images[name] = image
    }

    static let bakedImages: [Name: BakedImage] = Name.allCases.reduce(into: [:]) { baked, name in
        guard let source = decodeSourceImage(name),
              let rendered = bakeEngravedWordmark(source)
        else { return }
        baked[name] = rendered
    }

    private static func decodeSourceImage(_ name: Name) -> CGImage? {
        guard let url = Bundle.module.url(forResource: name.rawValue, withExtension: "png", subdirectory: "Bundled/Wordmarks"),
              let provider = CGDataProvider(url: url as CFURL)
        else { return nil }
        return CGImage(pngDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func bakeEngravedWordmark(_ source: CGImage) -> BakedImage? {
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

    private static func makeInvertedMask(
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

    private static func makeContext(width: Int, height: Int, colorSpace: CGColorSpace) -> CGContext? {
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
