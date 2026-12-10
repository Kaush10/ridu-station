import CoreText
import SwiftUI

public struct StationDisplayHeading: View {
    private let name: String
    private let size: CGFloat
    private let lineLimit: Int
    private let width: CGFloat?
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    @Environment(\.stationTypography) private var typography

    /// `width` pins Tektur's width axis (100 regular, 75 condensed); nil condenses long names on their own.
    public init(_ name: String, size: CGFloat = PublicType.displayName.size, lineLimit: Int = 1, width: CGFloat? = nil) {
        self.name = name
        self.size = size
        self.lineLimit = lineLimit
        self.width = width
    }

    public var body: some View {
        let text = name.uppercased()
        let pointSize = size * min(scale, PublicType.displayName.maxScale)
        let font = Tektur.font(size: pointSize, characterCount: text.count, width: width).map { Font($0) }
            ?? typography.font(.text(pointSize, .heavy))
        Text(text)
            .font(font)
            .foregroundStyle(LinearGradient.stationDisplay)
            .lineLimit(lineLimit)
            .minimumScaleFactor(0.6)
            .accessibilityLabel(name)
    }
}

public extension LinearGradient {
    /// The CRT poster heading's shading: flat white through its upper half, falling to steel at the foot. Marks that
    /// sit beside a heading wear it too.
    static var stationDisplay: LinearGradient { display(PublicColor.white, foot: PublicColor.displaySteel) }

    /// The same shading in pass yellow, for a deadline that is close.
    static var stationDisplayUrgent: LinearGradient { display(PublicColor.passYellow, foot: PublicColor.displayGold) }

    private static func display(_ face: Color, foot: Color) -> LinearGradient {
        LinearGradient(stops: [.init(color: face, location: 0), .init(color: face, location: 0.48),
                               .init(color: foot, location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
}

enum Tektur {
    private static let descriptor: CTFontDescriptor? = {
        guard let url = Bundle.module.url(forResource: "Tektur[wdth,wght]", withExtension: "ttf", subdirectory: "Tektur"),
              let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        else { return nil }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        return descriptors.first
    }()

    static func font(size: CGFloat, characterCount: Int, width: CGFloat? = nil) -> CTFont? {
        guard let descriptor else { return nil }
        let compression = min(max(CGFloat(characterCount - 10) / 10, 0), 1)
        let axes = [0x7764_7468: width ?? 100 - 25 * compression, 0x7767_6874: 800]
        let varied = CTFontDescriptorCreateCopyWithAttributes(descriptor, [kCTFontVariationAttribute: axes] as CFDictionary)
        return CTFontCreateWithFontDescriptor(varied, size, nil)
    }
}

private struct StationDisplayStamp: ViewModifier {
    @ScaledMetric(relativeTo: .caption) private var size: CGFloat = 11
    @Environment(\.stationTypography) private var typography

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: PublicRadius.displayStamp, style: .continuous)
        let label = content
            .font(typography.font(.lcd(size, .medium)))
            .tracking(size * 0.10)
            .foregroundStyle(PublicColor.white)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
        #if os(iOS)
        if #available(iOS 26.0, *) {
            label.glassEffect(.regular, in: shape)
        } else {
            label.background(.thinMaterial, in: shape)
        }
        #else
        label.background(.thinMaterial, in: shape)
        #endif
    }
}

public extension View {
    func stationDisplayStamp() -> some View {
        modifier(StationDisplayStamp())
    }
}
