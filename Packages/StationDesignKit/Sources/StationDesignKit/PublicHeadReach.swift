#if os(iOS)
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The head's reach below itself, so a thumb reaching for the top can't miss it: a downward pull that starts above
/// `floor` (in the window's points) moves the head, whatever the page under it is doing. It decides within the first few points, before the page's own scroll would
/// start, so taps, sideways drags, upward drags and everything below `floor` stay the page's untouched.
struct PublicHeadReach: UIGestureRecognizerRepresentable {
    let floor: CGFloat
    let isActive: () -> Bool
    let changed: (CGFloat) -> Void
    let ended: (CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Relay { Relay() }

    /// The pull reports through its own target instead of SwiftUI's action, which runs inside a view update: the head
    /// changes from there reached some of its parts and not others, leaving the lip short of the instrument.
    func makeUIGestureRecognizer(context: Context) -> Pull {
        let pull = Pull()
        pull.addTarget(context.coordinator, action: #selector(Relay.act(_:)))
        updateUIGestureRecognizer(pull, context: context)
        return pull
    }

    func updateUIGestureRecognizer(_ pull: Pull, context: Context) {
        pull.floor = floor
        pull.isActive = isActive
        context.coordinator.changed = changed
        context.coordinator.ended = ended
    }

    final class Relay: NSObject {
        var changed: (CGFloat) -> Void = { _ in }
        var ended: (CGFloat) -> Void = { _ in }

        @objc func act(_ pull: Pull) {
            switch pull.state {
            case .began, .changed: changed(pull.pulled)
            case .ended: ended(pull.speed)
            case .cancelled: ended(0)
            default: break
            }
        }
    }

    /// A pan, so the page's buttons give way to it as they do to a scroll, that claims one finger starting above the
    /// floor as soon as it has moved `decision` points down, and lets every other touch go just as soon. Scroll views
    /// wait those few points for it, so even a fast flick can't start the page first.
    final class Pull: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
        var floor: CGFloat = 0
        var isActive: () -> Bool = { false }
        private(set) var pulled: CGFloat = 0
        private var finger: UITouch?
        private var start: CGPoint = .zero
        private var samples: [(y: CGFloat, time: TimeInterval)] = []
        private static let decision: CGFloat = 4

        override init(target: Any?, action: Selector?) {
            super.init(target: target, action: action)
            delegate = self
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other.view is UIScrollView
        }

        /// Points per second over the last tenth of a second of the pull, so a pull held still before letting go isn't a
        /// flick.
        private(set) var speed: CGFloat = 0

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            if finger != nil {
                touches.forEach { ignore($0, for: event) }
                return
            }
            guard touches.count == 1, let touch = touches.first, touch.location(in: nil).y < floor, isActive() else {
                state = .failed
                return
            }
            super.touchesBegan(touches, with: event)
            finger = touch
            start = touch.location(in: nil)
            samples = [(start.y, touch.timestamp)]
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let finger, touches.contains(finger) else { return }
            let point = finger.location(in: nil), dx = point.x - start.x, dy = point.y - start.y
            samples.removeAll { finger.timestamp - $0.time > 0.1 }
            samples.append((point.y, finger.timestamp))
            pulled = dy
            switch state {
            case .possible:
                guard hypot(dx, dy) >= Self.decision else { return }
                state = dy > abs(dx) ? .began : .failed
            case .began, .changed:
                state = .changed
            default:
                break
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let finger, touches.contains(finger) else { return }
            samples.removeAll { finger.timestamp - $0.time > 0.1 }
            if let first = samples.first, let last = samples.last, last.time > first.time {
                speed = (last.y - first.y) / CGFloat(last.time - first.time)
            }
            state = state == .began || state == .changed ? .ended : .failed
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let finger, touches.contains(finger) else { return }
            state = state == .began || state == .changed ? .cancelled : .failed
        }

        override func reset() {
            super.reset()
            finger = nil
            pulled = 0
            speed = 0
            samples = []
        }
    }
}
#endif
