import QuartzCore
import SwiftUI

public struct CheckInHalo: View {
    private static let surface = PublicSurface(shape: .rounded(10), paints: [],
                                              shadows: [.outer(0, 0, 20, 0, 0xFFFFFFFF)])
    #if os(iOS)
    @Environment(\.self) private var environment
    #endif

    public init() {}

    public var body: some View {
        VisibleActivity(checksBothScrollAxes: true) { running in
            #if os(iOS)
            GeometryReader { box in
                let scale = environment.displayScale
                if let image = PublicSurfaceRasterCache.shared.image(for: Self.surface, size: box.size,
                                                                     scale: scale, environment: environment) {
                    HaloBitmap(image: image, running: running)
                        .frame(width: box.size.width, height: box.size.height)
                } else {
                    fallback(Self.surface.canvas, running: running)
                }
            }
            .padding(-Self.surface.outset)
            #else
            fallback(Self.surface.equatable(), running: running)
            #endif
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func fallback(_ face: some View, running: Bool) -> some View {
        if running {
            face.phaseAnimator([false, true]) { content, lit in
                content.opacity(lit ? 0.30 : 0.18)
            } animation: { _ in PublicMotion.checkInBreathe }
        } else {
            face.opacity(0.18)
        }
    }

    static func pulse(_ layer: CALayer, running: Bool) {
        let key = "checkInOpacity"
        guard running else {
            layer.removeAnimation(forKey: key)
            return
        }
        guard layer.animation(forKey: key) == nil else { return }
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 0.18
        pulse.toValue = 0.30
        pulse.duration = PublicMotion.checkInBreathDuration
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        layer.add(pulse, forKey: key)
    }
}

#if os(iOS)
private struct HaloBitmap: UIViewRepresentable {
    let image: CGImage
    let running: Bool

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.layer.opacity = 0.18
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        if view.image?.cgImage !== image { view.image = UIImage(cgImage: image) }
        CheckInHalo.pulse(view.layer, running: running)
    }

    static func dismantleUIView(_ view: UIImageView, coordinator: ()) {
        CheckInHalo.pulse(view.layer, running: false)
    }
}
#endif
