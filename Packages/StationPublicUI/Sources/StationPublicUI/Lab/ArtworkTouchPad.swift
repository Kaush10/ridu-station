#if DEBUG && os(iOS)
import SwiftUI
import UIKit

/// Keep the pinch centred under both fingers. Consume incremental changes so lifting one finger
/// can continue the same edit as a drag without resetting the scale or shifting the artwork.
struct ArtworkTouchPad: UIViewRepresentable {
    let frameSize: CGSize
    let change: (CGSize, CGFloat, CGPoint) -> Void
    let finish: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isMultipleTouchEnabled = true
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan))
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch))
        pinch.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(pinch)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.pad = self
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var pad: ArtworkTouchPad
        private var active = Set<ObjectIdentifier>()

        init(_ pad: ArtworkTouchPad) { self.pad = pad }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            gestureRecognizer.view === other.view
        }

        @objc func pan(_ gesture: UIPanGestureRecognizer) {
            track(gesture) { size in
                let delta = gesture.translation(in: gesture.view)
                gesture.setTranslation(.zero, in: gesture.view)
                pad.change(CGSize(width: delta.x / size.width, height: delta.y / size.height), 1, .zero)
            }
        }

        @objc func pinch(_ gesture: UIPinchGestureRecognizer) {
            track(gesture) { size in
                guard let view = gesture.view, gesture.numberOfTouches >= 2 else { return }
                let location = gesture.location(in: view)
                let anchor = CGPoint(x: 0.5 + (location.x - view.bounds.midX) / size.width,
                                     y: 0.5 + (location.y - view.bounds.midY) / size.height)
                pad.change(.zero, gesture.scale, anchor)
                gesture.scale = 1
            }
        }

        private func track(_ gesture: UIGestureRecognizer, update: (CGSize) -> Void) {
            let id = ObjectIdentifier(gesture)
            switch gesture.state {
            case .began, .changed:
                active.insert(id)
                if pad.frameSize.width > 0 && pad.frameSize.height > 0 { update(pad.frameSize) }
            case .ended, .failed, .cancelled:
                if gesture.state == .ended, pad.frameSize.width > 0 && pad.frameSize.height > 0 {
                    update(pad.frameSize)
                }
                active.remove(id)
                if active.isEmpty { pad.finish() }
            default: break
            }
        }
    }
}
#endif
