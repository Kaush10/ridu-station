import StationDesignKit
import SwiftUI

/// An agent, boss or mode name in the display face. Cards draw it as a symbol so the heading stays the app's own.
nonisolated struct ShareCardHeading: Hashable, Sendable {
    let text: String
    let size: CGFloat

    var lineHeight: CGFloat { (size * 1.22).rounded() }
    var baseline: CGFloat { ShareCardTextStyle.baseline(size: size, lineHeight: lineHeight, ascent: 1, descent: 0.3) }
}

struct ShareCardHeadingSymbol: View {
    let heading: ShareCardHeading

    var body: some View {
        StationDisplayHeading(heading.text, size: heading.size, width: 100)
            .tracking(-0.025 * heading.size)
            .fixedSize()
            .alignmentGuide(.top) { $0[.firstTextBaseline] - heading.baseline }
            .frame(height: heading.lineHeight, alignment: .topLeading)
            .dynamicTypeSize(.large)
    }
}
