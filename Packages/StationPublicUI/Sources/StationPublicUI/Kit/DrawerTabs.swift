import StationDesignKit
import SwiftUI

nonisolated struct DrawerTabTrack {
    let width: CGFloat
    let count: Int
    static let spacing: CGFloat = 2

    var step: CGFloat { (width + Self.spacing) / CGFloat(count) }

    func page(at x: CGFloat) -> CGFloat {
        clamped((x + Self.spacing / 2) / step - 0.5)
    }

    func destination(at x: CGFloat, velocity: CGFloat) -> Int {
        // Ignore slow corrections, then project a short coast in the release direction.
        let speed = velocity / step
        let coast = max(0, abs(speed) - 3) * 0.13
        return Int(clamped(page(at: x) + (speed < 0 ? -coast : coast)).rounded())
    }

    private func clamped(_ page: CGFloat) -> CGFloat {
        min(CGFloat(count - 1), max(0, page))
    }
}

struct DrawerTabs<Item: Hashable>: View {
    let items: [Item]
    let selection: Item
    let title: (Item) -> String
    let symbol: (Item) -> String
    let detail: (Item) -> String
    let identifier: String
    var progress: CGFloat?
    var scrub: ((CGFloat) -> Void)?
    let select: (Item) -> Void
    @State private var width: CGFloat = 0
    @Environment(\.stationDrawerLandedLarge) private var full
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if full {
            let track = DrawerTabTrack(width: width, count: items.count)
            HStack(spacing: DrawerTabTrack.spacing) {
                ForEach(items, id: \.self) { item in
                    key(item)
                }
            }
            .background {
                if let progress, !reduceMotion {
                    GeometryReader { box in
                        let step = DrawerTabTrack(width: box.size.width, count: items.count).step
                        AgentSheetStyle.satin(PublicRadius.iconWell)
                            .frame(width: step - DrawerTabTrack.spacing)
                            .offset(x: step * progress)
                    }
                }
            }
            .overlay {
                if let progress, !reduceMotion {
                    // Reveal the dark ink only where the sliding satin key passes under each label.
                    GeometryReader { box in
                        let step = DrawerTabTrack(width: box.size.width, count: items.count).step
                        HStack(spacing: DrawerTabTrack.spacing) {
                            ForEach(items, id: \.self) { item in
                                label(item, ink: PublicColor.chromeSatinInk)
                            }
                        }
                        .frame(width: box.size.width)
                        .offset(x: -step * progress)
                        .frame(width: step - DrawerTabTrack.spacing, alignment: .leading)
                        .clipShape(.rect(cornerRadius: PublicRadius.iconWell))
                        .offset(x: step * progress)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .contentShape(.rect)
            .highPriorityGesture(DragGesture(minimumDistance: 5)
                .onChanged { value in scrub?(track.page(at: value.location.x)) }
                .onEnded { value in
                    select(items[track.destination(at: value.location.x, velocity: value.velocity.width)])
                },
                isEnabled: scrub != nil)
            .padding(4)
            .background {
                PublicSurface.instrumentWell(radius: PublicRadius.well)
                    .overlay { CRTGlass(radius: PublicRadius.well, depth: .strip).opacity(0.42) }
            }
            .drawerFrame()
            .environment(\.stationSheetSurface, .solid)
            .padding(.horizontal, PublicMetric.gutter + (progress == nil ? 4 : 0))
            .padding(.top, 14)
            .padding(.bottom, 2)
            .background {
                LinearGradient(stops: [.init(color: .clear, location: 0),
                                       .init(color: PublicColor.recess.opacity(0.92), location: 0.24),
                                       .init(color: PublicColor.recess, location: 0.44)],
                               startPoint: .top, endPoint: .bottom)
                    .padding(.top, -24)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("\(identifier).tabs")
            .transition(.opacity.animation(PublicMotion.wellReduced))
        }
    }

    private func label(_ item: Item, ink: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol(item))
                .fixedPublicFont(.symbol(17, .semibold))
                .foregroundStyle(ink)
                .frame(height: 20)
            Text(title(item))
                .publicText(PublicTextStyle(13, .semibold, maxScale: 1.3), color: ink)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 5)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 50)
    }

    private func key(_ item: Item) -> some View {
        let selected = item == selection
        let ink = selected && (progress == nil || reduceMotion) ? PublicColor.chromeSatinInk : PublicColor.figureDim
        return Button { select(item) } label: {
            label(item, ink: ink)
                .background {
                    if progress == nil || reduceMotion {
                        AgentSheetStyle.satin(PublicRadius.iconWell)
                            .scaleEffect(selected || reduceMotion ? 1 : 0.94)
                            .opacity(selected ? 1 : 0)
                    }
                }
                .contentShape(.rect)
                .animation(PublicMotion.reducedToFade(PublicMotion.tabSnap, reduceMotion), value: selected)
        }
        .buttonStyle(AgentsPressStyle())
        .accessibilityLabel(title(item))
        .accessibilityValue(detail(item))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("\(identifier).tab.\(String(describing: item))")
    }
}
