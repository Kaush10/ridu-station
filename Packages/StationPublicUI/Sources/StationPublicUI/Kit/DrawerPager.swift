import StationDesignKit
import SwiftUI

/// Both gestures use page units. Only a release or tap commits the selection.
nonisolated struct DrawerPaging {
    let count: Int
    let index: Int

    func position(translation: CGFloat, width: CGFloat) -> CGFloat {
        let raw = CGFloat(index) - translation / max(1, width)
        let edge = clamped(raw)
        let excess = raw - edge
        return edge + 0.12 * excess / (0.12 + abs(excess))
    }

    func destination(projected: CGFloat?, width: CGFloat) -> Int {
        guard let projected else { return index }
        let target = Int(position(translation: projected, width: width).rounded())
        return min(index + 1, max(index - 1, target))
    }

    func clamped(_ progress: CGFloat) -> CGFloat {
        min(CGFloat(count - 1), max(0, progress))
    }

    func height(at progress: CGFloat, heights: [CGFloat]) -> CGFloat {
        let position = clamped(progress)
        let left = Int(position)
        let right = min(left + 1, count - 1)
        return heights[left] + (heights[right] - heights[left]) * (position - CGFloat(left))
    }
}

@Observable final class DrawerDrag {
    var position: CGFloat?
}

struct DrawerPager<Item: Hashable, Screen: View, Page: View>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    let symbol: (Item) -> String
    let detail: (Item) -> String
    let identifier: String
    let height: (Item, CGFloat) -> CGFloat
    @State var drag = DrawerDrag()
    @ViewBuilder let screen: (CGFloat) -> Screen
    @ViewBuilder let page: (Item, CGFloat) -> Page
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.stationDrawerLandedLarge) private var full
    @State private var expandedSize: CGSize = .zero

    var body: some View {
        let index = full ? items.firstIndex(of: selection) ?? 0 : 0
        let paging = DrawerPaging(count: items.count, index: index)
        let position = { reduced || !full ? CGFloat(index) : drag.position ?? CGFloat(index) }
        VStack(spacing: 0) {
            GeometryReader { proxy in
                let width = proxy.size.width
                // A downward sheet drag reveals less of the expanded page. Keep its layout intact until landing.
                let viewport = full && expandedSize.width == width ? max(expandedSize.height, proxy.size.height) : proxy.size.height
                let heights = items.map { height($0, viewport) }
                // Give each page its own resting frame. Pages slide in front of the independently resizing screen.
                ZStack(alignment: .bottom) {
                    ForEach(Array(items.prefix(full ? items.count : 1).enumerated()), id: \.element) { offset, item in
                        let visible = offset == index
                        let available = max(1, viewport - heights[offset] - 12)
                        let face = page(item, available)
                            .padding(.horizontal, PublicMetric.gutter)
                            .frame(width: width, height: available, alignment: .top)
                        DrawerMotion {
                            face
                                .offset(x: reduced ? 0 : (CGFloat(offset) - position()) * width)
                                .opacity(!reduced || visible ? 1 : 0)
                                .allowsHitTesting(visible && drag.position == nil)
                                .accessibilityHidden(!visible)
                        }
                    }
                }
                .frame(width: width, height: viewport, alignment: .bottom)
                .background(alignment: .top) {
                    DrawerMotion {
                        let current = paging.height(at: position(), heights: heights)
                        screen(current)
                            .frame(height: current)
                            .padding(.horizontal, PublicMetric.gutter)
                    }
                }
                .contentShape(.rect)
                .drawerPan(enabled: full) { translation in
                    drag.position = paging.position(translation: translation, width: width)
                } released: { projected in
                    settle(items[paging.destination(projected: projected, width: width)])
                }
                .accessibilityScrollAction { edge in
                    guard full else { return }
                    if edge == .leading || edge == .trailing {
                        settle(items[Int(paging.clamped(CGFloat(index + (edge == .trailing ? 1 : -1))))])
                    }
                }
            }
            .onGeometryChange(for: CGSize.self) { [isFull = full] in isFull ? $0.size : .zero } action: { size in
                if size.width != expandedSize.width || size.height > expandedSize.height { expandedSize = size }
            }
            DrawerTabs(items: items, selection: selection, title: title, symbol: symbol, detail: detail,
                       identifier: identifier, progress: { paging.clamped(position()) },
                       scrub: { drag.position = paging.clamped($0) }, select: settle)
        }
        .onChange(of: full) { drag.position = nil }
        .animation(reduced ? PublicMotion.wellReduced : PublicMotion.deckMorph, value: selection)
    }

    private func settle(_ item: Item) {
        withAnimation(reduced ? PublicMotion.wellReduced : PublicMotion.deckMorph) {
            selection = item
            drag.position = nil
        }
    }
}

// Keep the drag observation inside the moving layers, away from page builders and tab readouts.
private struct DrawerMotion<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View { content() }
}
