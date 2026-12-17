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

struct DrawerPager<Item: Hashable, Screen: View, Page: View>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    let symbol: (Item) -> String
    let detail: (Item) -> String
    let identifier: String
    let height: (Item, CGFloat) -> CGFloat
    @ViewBuilder let screen: (CGFloat) -> Screen
    @ViewBuilder let page: (Item, CGFloat) -> Page
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var drag: CGFloat?

    var body: some View {
        let index = items.firstIndex(of: selection) ?? 0
        let paging = DrawerPaging(count: items.count, index: index)
        let position = reduced ? CGFloat(index) : drag ?? CGFloat(index)
        VStack(spacing: 0) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let heights = items.map { height($0, proxy.size.height) }
                let current = paging.height(at: position, heights: heights)
                let viewport = max(1, proxy.size.height - current - 12)
                VStack(spacing: 12) {
                    screen(current)
                        .frame(height: current)
                        .padding(.horizontal, PublicMetric.gutter)
                    ZStack(alignment: .top) {
                        ForEach(Array(items.enumerated()), id: \.element) { offset, item in
                            let visible = item == selection
                            // Size the contents for their resting page, and move the outer edges with the screen.
                            let available = max(1, proxy.size.height - heights[offset] - 12)
                            page(item, available)
                                .padding(.horizontal, PublicMetric.gutter)
                                .frame(width: width, height: viewport, alignment: .top)
                                .offset(x: reduced ? 0 : (CGFloat(offset) - position) * width)
                                .opacity(!reduced || visible ? 1 : 0)
                                .allowsHitTesting(visible && drag == nil)
                                .accessibilityHidden(!visible)
                        }
                    }
                }
                .frame(width: width, height: proxy.size.height, alignment: .top)
                .contentShape(.rect)
                .drawerPan { translation in
                    drag = paging.position(translation: translation, width: width)
                } released: { projected in
                    settle(items[paging.destination(projected: projected, width: width)])
                }
                .accessibilityScrollAction { edge in
                    if edge == .leading || edge == .trailing {
                        settle(items[Int(paging.clamped(CGFloat(index + (edge == .trailing ? 1 : -1))))])
                    }
                }
            }
            DrawerTabs(items: items, selection: selection, title: title, symbol: symbol, detail: detail,
                       identifier: identifier, progress: paging.clamped(position), scrub: { drag = paging.clamped($0) },
                       select: settle)
        }
        .animation(reduced ? PublicMotion.wellReduced : PublicMotion.deckMorph, value: selection)
    }

    private func settle(_ item: Item) {
        withAnimation(reduced ? PublicMotion.wellReduced : PublicMotion.deckMorph) {
            selection = item
            drag = nil
        }
    }
}
