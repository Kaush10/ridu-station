import StationCore
import StationDesignKit
import SwiftUI

/// R1 to R5 on one track. The raised key slides under a finger and stays held down until it lifts; the refinement
/// changes as the key crosses each step. Taps and VoiceOver use the five buttons.
struct WEngineRefinementKeys: View {
    let refinement: WEngineRefinement
    let owned: WEngineRefinement?
    let select: (WEngineRefinement) -> Void

    @State private var pressed: WEngineRefinement?
    @State private var slide: RefinementSlide?
    /// How far the last slide moved the key, and all the slides before it. Kept after the finger lifts, so that only the
    /// key's anchor ever springs: two springs that must cancel out can start a frame apart, and the key would jump.
    @State private var travelled: CGFloat = 0
    @State private var carried: CGFloat = 0
    @State private var width: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var ranks: [WEngineRefinement] { WEngineRefinement.allCases }
    private var index: Int { ranks.firstIndex(of: refinement) ?? 0 }

    var body: some View {
        HStack(spacing: DrawerTabTrack.spacing) {
            ForEach(ranks, id: \.self) { rank in
                key(rank)
            }
        }
        .background { raisedKey }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contentShape(.rect)
        .slidePan { start, x in
            let track = DrawerTabTrack(width: width, count: ranks.count)
            if slide == nil { settle() }
            let next = slide?.moved(to: x) ?? RefinementSlide(from: start, to: x, key: index, on: track)
            slide = next
            let rank = ranks[next.step(on: track)]
            if rank != refinement { select(rank) }
        } released: {
            travelled = slide?.travel(on: DrawerTabTrack(width: width, count: ranks.count)) ?? travelled
            slide = nil
        }
        .padding(2)
        .publicSurface(.well(radius: PublicRadius.lcd))
    }

    private func settle() {
        carried += travelled
        travelled = 0
    }

    private func key(_ rank: WEngineRefinement) -> some View {
        let selected = rank == refinement
        return Button {
            settle()
            if !selected { select(rank) }
        } label: {
            Text("R\(rank.rawValue)")
                .publicText(PublicTextStyle(12, selected ? .bold : .semibold,
                                            color: selected ? PublicColor.text : PublicColor.muted))
                .frame(maxWidth: .infinity, minHeight: PublicMetric.tap)
                .publicPressed(slide == nil ? pressed == rank : selected, release: PublicMotion.passLatch)
                .contentShape(.rect)
        }
        .buttonStyle(PressReportStyle { down in
            if down { pressed = rank } else if pressed == rank { pressed = nil }
        })
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(rank == owned ? "Yours" : "")
        .accessibilityIdentifier("wEngine.refinement.r\(rank.rawValue)")
    }

    private var raisedKey: some View {
        GeometryReader { box in
            let track = DrawerTabTrack(width: box.size.width, count: ranks.count)
            let grabbed = reduceMotion ? nil : slide
            let travel = grabbed?.travel(on: track) ?? travelled
            let anchor = (grabbed?.anchor ?? CGFloat(index) - travelled) - carried
            PublicSurface.metalKey(shape: .rounded(PublicRadius.iconWell))
                .publicPressed(slide != nil || pressed == refinement, release: PublicMotion.passLatch)
                .frame(width: max(0, track.step - DrawerTabTrack.spacing))
                .modifier(RefinementKeyPlace(anchor: anchor, carried: carried, travel: travel, track: track))
                .animation(PublicMotion.unlessReduced(PublicMotion.passLatch, reduceMotion), value: anchor)
                // Reduce Motion fades the key from step to step instead of moving it.
                .id(reduceMotion ? index : 0)
                .transition(.opacity)
        }
    }
}

/// The key springs to where the finger took hold, and from there tracks it exactly until it lifts.
private struct RefinementKeyPlace: ViewModifier, Animatable {
    var anchor: CGFloat
    let carried: CGFloat
    let travel: CGFloat
    let track: DrawerTabTrack

    nonisolated var animatableData: CGFloat {
        get { anchor }
        set { anchor = newValue }
    }

    func body(content: Content) -> some View {
        let start = anchor + carried
        content.offset(x: track.step * (start + RefinementSlide.travel(travel, from: start, on: track)))
    }
}

/// A finger sliding the key. Put down on the key, it keeps its grip; put down elsewhere, the key comes to it.
nonisolated struct RefinementSlide: Equatable {
    private let grip: CGFloat
    private let x: CGFloat
    /// The page the slide began on.
    let anchor: CGFloat

    init(from start: CGFloat, to x: CGFloat, key index: Int, on track: DrawerTabTrack) {
        let offset = (CGFloat(index) + 0.5) * track.step - DrawerTabTrack.spacing / 2 - start
        let grip = abs(offset) <= track.step / 2 ? offset : 0
        self.init(grip: grip, x: x, anchor: track.page(at: x + grip))
    }

    private init(grip: CGFloat, x: CGFloat, anchor: CGFloat) {
        self.grip = grip
        self.x = x
        self.anchor = anchor
    }

    func moved(to x: CGFloat) -> RefinementSlide { RefinementSlide(grip: grip, x: x, anchor: anchor) }

    func page(on track: DrawerTabTrack) -> CGFloat { track.page(at: x + grip) }

    func travel(on track: DrawerTabTrack) -> CGFloat { page(on: track) - anchor }

    func step(on track: DrawerTabTrack) -> Int { Int(page(on: track).rounded()) }

    /// The travel that keeps a key still springing to its anchor on the track. The spring's own overshoot is untouched.
    static func travel(_ travel: CGFloat, from anchor: CGFloat, on track: DrawerTabTrack) -> CGFloat {
        min(max(0, CGFloat(track.count - 1) - anchor), max(min(0, -anchor), travel))
    }
}

private struct PressReportStyle: ButtonStyle {
    let report: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.onChange(of: configuration.isPressed) { _, down in report(down) }
    }
}
