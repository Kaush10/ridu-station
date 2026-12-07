import StationCore
import SwiftUI

/// An anodized charcoal card: a hairline rim and a faint lit lip along the top edge.
struct Well<Content: View>: View {
    var padding: CGFloat = 10
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: WatchRadius.well)
                    .fill(WatchColor.well)
                    .overlay {
                        RoundedRectangle(cornerRadius: WatchRadius.well)
                            .strokeBorder(LinearGradient(colors: [WatchColor.wellRim, WatchColor.wellLip],
                                                         startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
                    }
            }
    }
}

/// A small uppercase label above a reading.
struct Kicker: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text.uppercased())
            .font(WatchType.kicker)
            .tracking(0.6)
            .foregroundStyle(WatchColor.muted)
            .lineLimit(1)
    }
}

/// One meter as a slim bar; an unread meter stays dark rather than reading zero.
struct MeterBar: View {
    let fraction: Double?
    let tint: Color

    var body: some View {
        WatchColor.track
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    tint.frame(width: proxy.size.width * min(1, max(0, fraction ?? 0)))
                }
            }
            .frame(height: 5)
            .clipShape(Capsule())
            .accessibilityHidden(true)
    }
}

struct UnsyncedPage: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "iphone.radiowaves.left.and.right")
                .font(WatchType.hero)
                .foregroundStyle(WatchColor.phosphor)
            Text("Open Ridu Station on iPhone")
                .font(WatchType.action)
                .foregroundStyle(WatchColor.text)
                .multilineTextAlignment(.center)
            Text("Battery, dailies and deadlines sync here.")
                .font(WatchType.caption)
                .foregroundStyle(WatchColor.detail)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(WatchColor.ground, for: .navigation)
        .navigationTitle("Ridu Station")
    }
}
