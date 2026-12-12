import StationDesignKit
import SwiftUI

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
        ZStack {
            content.id(id)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .opacity.combined(with: .offset(y: 8)).combined(with: .scale(scale: 0.97)),
                    removal: .opacity
                ))
        }
        .animation(PublicMotion.reducedToFade(PublicMotion.headDrum, reduceMotion), value: id)
    }
}

/// Yield vertical movement to the system sheet. Horizontal pulls resist near the edge of the gutter.
private struct DeckPager: ViewModifier {
    let enabled: Bool
    let page: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState(resetTransaction: Transaction(animation: PublicMotion.passLatch)) private var pull: CGFloat = 0

    func body(content: Content) -> some View {
        if enabled {
            content
                .offset(x: reduceMotion ? 0 : pull)
                // Below 22 pt the drag starts before the sheet's own pull and holds the drawer on its half.
                .simultaneousGesture(DragGesture(minimumDistance: 22)
                    .updating($pull) { drag, offset, _ in
                        let delta = drag.translation
                        guard !reduceMotion, DeckSwipe.horizontal(delta) else { return }
                        offset = DeckSwipe.offset(delta.width)
                    }
                    .onEnded { drag in
                        if let step = DeckSwipe.step(drag.translation, predicted: drag.predictedEndTranslation) {
                            page(step)
                        }
                    })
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

struct DeckPageControls: View {
    let subject: String
    let counter: String
    let canPage: (Int) -> Bool
    let page: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            key(-1)
            Text(counter).publicRoll(counter)
                .fixedPublicFont(.lcd(12, .medium)).tracking(0.96)
                .foregroundStyle(PublicColor.onAirPhosphor)
                .publicGlow(PublicColor.lcdGlow, radius: 3)
                .fixedSize()
            key(1)
        }
    }

    private func key(_ step: Int) -> some View {
        Button { page(step) } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .fixedPublicFont(.symbol(13, .semibold))
                .foregroundStyle(PublicColor.onAirPhosphor.opacity(canPage(step) ? 1 : 0.28))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(AgentsPressStyle())
        .disabled(!canPage(step))
        .accessibilityLabel(step < 0 ? "Previous \(subject)" : "Next \(subject)")
    }
}
