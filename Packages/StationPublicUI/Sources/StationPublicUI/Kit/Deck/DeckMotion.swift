import StationDesignKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

extension View {
    func drawerFrame() -> some View {
        padding(4).publicSurface(.drawerTile(radius: 16))
    }

    /// Change the face inside a stationary bezel. Keep the buttons and the sheet measurement alive.
    func deckFace<ID: Hashable>(_ id: ID) -> some View {
        modifier(DeckFace(id: id))
    }

    func deckPager(enabled: Bool = true, page: @escaping (Int) -> Void) -> some View {
        modifier(DeckPager(enabled: enabled, page: page))
    }
}

private struct DeckFace<ID: Hashable>: ViewModifier {
    let id: ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        ZStack(alignment: .top) {
            content.id(id)
                .transition(.opacity.animation(PublicMotion.wellReduced))
        }
        .animation(PublicMotion.reducedToFade(PublicMotion.deckMorph, reduceMotion), value: id)
    }
}

/// Yield vertical movement to the system sheet. Horizontal pulls resist near the edge of the gutter.
private struct DeckPager: ViewModifier {
    let enabled: Bool
    let page: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pull: CGFloat = 0

    func body(content: Content) -> some View {
        if enabled {
            content
                .offset(x: reduceMotion ? 0 : pull)
                .deckSwipe { translation in
                    if !reduceMotion { pull = DeckSwipe.offset(translation) }
                } end: { step in
                    withAnimation(PublicMotion.unlessReduced(PublicMotion.passLatch, reduceMotion)) { pull = 0 }
                    if let step { page(step) }
                }
                .accessibilityAdjustableAction { page($0 == .increment ? 1 : -1) }
        } else {
            content
        }
    }
}

nonisolated enum DeckSwipe {
    static func horizontal(_ delta: CGSize) -> Bool { abs(delta.width) > abs(delta.height) * 1.5 }

    static func offset(_ width: CGFloat) -> CGFloat { 16 * width / (16 + abs(width)) }

    static func step(_ delta: CGSize, predicted: CGSize) -> Int? {
        guard horizontal(delta), abs(delta.width) >= 12,
              abs(delta.width) >= 32 || (horizontal(predicted) && abs(predicted.width) >= 64
                  && predicted.width.sign == delta.width.sign) else { return nil }
        return delta.width < 0 ? 1 : -1
    }
}

struct DeckTabPressStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .brightness(pressed ? -0.1 : 0)
            .scaleEffect(x: 1, y: reduceMotion ? 1 : pressed ? 0.90 : selected ? 1 : 0.96, anchor: .top)
            .animation(PublicMotion.reducedToFade(pressed ? PublicMotion.press : PublicMotion.passLatch, reduceMotion),
                       value: pressed)
            .animation(PublicMotion.unlessReduced(selected ? PublicMotion.passLatch : PublicMotion.tabSnap, reduceMotion),
                       value: selected)
    }
}

extension View {
    func deckSwipe(changed: @escaping (CGFloat) -> Void = { _ in },
                    end: @escaping (Int?) -> Void) -> some View {
        #if os(iOS)
        gesture(DeckPan(changed: { delta, _ in changed(delta) }) { delta, projected in
            end(projected.flatMap { DeckSwipe.step(delta, predicted: $0) })
        })
        #else
        simultaneousGesture(DragGesture()
            .onChanged { if DeckSwipe.horizontal($0.translation) { changed($0.translation.width) } }
            .onEnded { end(DeckSwipe.step($0.translation, predicted: $0.predictedEndTranslation)) })
        #endif
    }

    func drawerPan(enabled: Bool, changed: @escaping (CGFloat) -> Void, released: @escaping (CGFloat?) -> Void) -> some View {
        #if os(iOS)
        gesture(DeckPan(enabled: enabled, changed: { delta, _ in changed(delta) }) { _, projected in released(projected?.width) })
        #else
        simultaneousGesture(DragGesture()
            .onChanged { if DeckSwipe.horizontal($0.translation) { changed($0.translation.width) } }
            .onEnded { released(DeckSwipe.horizontal($0.translation) ? $0.predictedEndTranslation.width : nil) }, isEnabled: enabled)
        #endif
    }

    /// A sideways slide by where the finger went down and where it is now, both across this view. `released` also
    /// runs when the slide is cancelled.
    func slidePan(changed: @escaping (_ start: CGFloat, _ x: CGFloat) -> Void, released: @escaping () -> Void) -> some View {
        #if os(iOS)
        gesture(DeckPan(changed: { delta, x in changed(x - delta, x) }) { _, _ in released() })
        #else
        simultaneousGesture(DragGesture()
            .onChanged { if DeckSwipe.horizontal($0.translation) { changed($0.startLocation.x, $0.location.x) } }
            .onEnded { _ in released() })
        #endif
    }
}

#if os(iOS)
private struct DeckPan: UIGestureRecognizerRepresentable {
    var enabled = true
    /// The travel since touch-down, and the finger's place across the view.
    let changed: (CGFloat, CGFloat) -> Void
    let end: (CGSize, CGSize?) -> Void

    func makeUIGestureRecognizer(context: Context) -> Pan {
        let pan = Pan()
        pan.isEnabled = enabled
        pan.maximumNumberOfTouches = 1
        pan.delegate = pan
        return pan
    }

    func updateUIGestureRecognizer(_ pan: Pan, context: Context) {
        pan.isEnabled = enabled
    }

    func handleUIGestureRecognizerAction(_ pan: Pan, context: Context) {
        let translation = pan.translation(in: nil)
        let delta = CGSize(width: translation.x + pan.lead.x, height: translation.y + pan.lead.y)
        switch pan.state {
        case .began, .changed: changed(delta.width, context.converter.localLocation.x)
        case .ended:
            let velocity = pan.velocity(in: nil)
            let projected = CGSize(width: delta.width + velocity.x * 0.15, height: delta.height + velocity.y * 0.15)
            end(delta, projected)
        case .cancelled, .failed: end(delta, nil)
        default: break
        }
    }

    final class Pan: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
        var lead = CGPoint.zero

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            let travel = translation(in: nil)
            lead = travel
            let direction = travel == .zero ? velocity(in: nil) : travel
            return DeckSwipe.horizontal(CGSize(width: direction.x, height: direction.y))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other === (other.view as? UIScrollView)?.panGestureRecognizer
        }
    }
}
#endif
