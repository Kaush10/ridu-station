import CoreGraphics

nonisolated enum SidebarBlurPresentation {
    static let maxFraction: CGFloat = 0.16
    static let scrimMaxOpacity: Double = 0.18

    static func fraction(progress: CGFloat, presented: Bool, foreground: Bool) -> CGFloat? {
        guard presented, foreground, progress > 0 else { return nil }
        return maxFraction * min(progress, 1)
    }
}

#if os(iOS)
import StationDesignKit
import SwiftUI
import UIKit

extension SidebarBlurPresentation {
    static let style = UIBlurEffect.Style.systemUltraThinMaterialDark
}

struct SidebarPageMotion: ViewModifier {
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @State private var shadow: UIImage?

    let motion: SidebarMotionModel
    let width: CGFloat
    let height: CGFloat
    let radius: CGFloat
    let top: CGFloat
    let bottom: CGFloat
    let presentsSidebar: Bool

    func body(content: Content) -> some View {
        let progress = motion.progress(for: width)
        content
            .clipShape(SidebarPageClip(radius: radius, top: top, bottom: bottom, enabled: presentsSidebar))
            .overlay(alignment: .topLeading) {
                ZStack {
                    SidebarPageBackdrop(progress: progress, presented: presentsSidebar, foreground: scenePhase == .active,
                                        radius: radius)
                    PublicColor.black.opacity(SidebarBlurPresentation.scrimMaxOpacity * progress)
                        .overlay {
                            SidebarLeadingEdge(radius: radius, inset: 0.5 / displayScale)
                                .stroke(PublicColor.white.opacity(0.09), lineWidth: 1 / displayScale)
                                .opacity(progress)
                        }
                        .clipShape(SidebarPageClip(radius: radius, top: 0, bottom: 0, enabled: presentsSidebar))
                }
                .frame(height: height)
                .offset(y: -top)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            }
            .background(alignment: .topLeading) {
                if let shadow {
                    Image(uiImage: shadow)
                        .offset(x: -SidebarPageShadow.margin, y: -top)
                        .opacity(progress)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .offset(x: motion.position(for: width))
            .task(id: ScreenEdge(height: height, radius: radius)) {
                shadow = StationPerf.withInterval("StationShell.edgeShadow") {
                    SidebarPageShadow.render(height: height, radius: radius)
                }
            }
    }

    private struct ScreenEdge: Equatable {
        let height: CGFloat
        let radius: CGFloat
    }
}

private struct SidebarPageBackdrop: View, Animatable {
    var progress: CGFloat
    let presented: Bool
    let foreground: Bool
    let radius: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        if let fraction = SidebarBlurPresentation.fraction(progress: progress, presented: presented, foreground: foreground) {
            SidebarBackdropEffect(fraction: fraction, radius: radius)
                .transition(.identity)
        }
    }
}

private struct SidebarBackdropEffect: UIViewRepresentable {
    let fraction: CGFloat
    let radius: CGFloat

    func makeUIView(context: Context) -> SidebarBackdropView {
        let view = SidebarBackdropView(effect: nil)
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: SidebarBackdropView, context: Context) {
        view.apply(fraction: fraction, radius: radius)
    }

    static func dismantleUIView(_ view: SidebarBackdropView, coordinator: ()) {
        view.clear()
    }
}

private final class SidebarBackdropView: UIVisualEffectView {
    private var animator: UIViewPropertyAnimator?
    /// Open at rest, the blur is frozen where the animator left it. A paused animator keeps its animations on the
    /// layers, so the app would never read as idle while the sidebar stays open.
    private var settled = false
    private var settling = false
    private var fraction: CGFloat = 0
    private var radius: CGFloat = 0
    private var maskBounds: CGRect = .null
    private let outline = UIView()

    func apply(fraction: CGFloat, radius: CGFloat) {
        self.fraction = fraction
        if self.radius != radius {
            self.radius = radius
            maskBounds = .null
            setNeedsLayout()
        }
        updateEffect()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { resetEffect() } else { updateEffect() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard maskBounds != bounds else { return }
        maskBounds = bounds
        outline.frame = bounds
        outline.backgroundColor = .black
        outline.layer.cornerRadius = radius
        outline.layer.maskedCorners = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
        mask = radius > 0 ? outline : nil
    }

    func clear() {
        fraction = 0
        resetEffect()
    }

    private func resetEffect() {
        if animator?.state == .active { animator?.stopAnimation(true) }
        animator = nil
        settled = false
        effect = nil
    }

    private func updateEffect() {
        guard window != nil, fraction > 0 else { return }
        let atRest = fraction == SidebarBlurPresentation.maxFraction
        if settled {
            guard !atRest else { return }
            settled = false
        }
        if animator?.state != .active {
            effect = nil
            let blur = UIBlurEffect(style: SidebarBlurPresentation.style)
            let next = UIViewPropertyAnimator(duration: 1, curve: .linear) { [weak self] in
                self?.effect = blur
            }
            next.pausesOnCompletion = true
            // SwiftUI inserts this view with UIKit animations off. The animator would then capture
            // nothing and show the effect at full strength, whatever `fractionComplete` says.
            let animationsEnabled = UIView.areAnimationsEnabled
            UIView.setAnimationsEnabled(true)
            next.startAnimation()
            next.pauseAnimation()
            UIView.setAnimationsEnabled(animationsEnabled)
            animator = next
        }
        if animator?.fractionComplete != fraction {
            animator?.fractionComplete = fraction
        }
        if atRest, !settling, animator?.state == .active {
            // Finish on a later turn of the main queue, after the paused animator has been committed. Finished in the
            // transaction that made it, as when the page opens already at rest, `.current` keeps no blur at all.
            settling = true
            DispatchQueue.main.async { [weak self] in self?.settle() }
        }
    }

    private func settle() {
        settling = false
        guard window != nil, fraction == SidebarBlurPresentation.maxFraction,
              let held = animator, held.state == .active else { return }
        held.stopAnimation(false)
        held.finishAnimation(at: .current)
        animator = nil
        settled = true
    }
}

nonisolated struct SidebarPageClip: Shape {
    let radius: CGFloat
    let top: CGFloat
    let bottom: CGFloat
    let enabled: Bool

    func path(in rect: CGRect) -> Path {
        // Keep the page's navigation and scroll state mounted across presentation.
        guard enabled else { return Path(.infinite) }
        let bounds = CGRect(x: rect.minX, y: rect.minY - top, width: rect.width,
                            height: rect.height + top + bottom)
        return UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: radius, style: .circular)
            .path(in: bounds)
    }
}

nonisolated private struct SidebarLeadingEdge: Shape {
    let radius: CGFloat
    let inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let x = rect.minX + inset, top = rect.minY + inset, bottom = rect.maxY - inset
        let r = max(0, radius - inset)
        let handle = r * (1 - 0.552_284_75)
        return Path { path in
            path.move(to: CGPoint(x: x + r, y: top))
            path.addCurve(to: CGPoint(x: x, y: top + r), control1: CGPoint(x: x + handle, y: top),
                          control2: CGPoint(x: x, y: top + handle))
            path.addLine(to: CGPoint(x: x, y: bottom - r))
            path.addCurve(to: CGPoint(x: x + r, y: bottom), control1: CGPoint(x: x, y: bottom - handle),
                          control2: CGPoint(x: x + handle, y: bottom))
        }
    }
}

enum SidebarPageShadow {
    static let margin: CGFloat = 160

    static func render(height: CGFloat, radius: CGFloat) -> UIImage? {
        guard height > 0 else { return nil }
        let size = CGSize(width: margin + radius + 1, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { image in
            let context = image.cgContext
            let shape = UIBezierPath(
                roundedRect: CGRect(x: margin, y: 0, width: 480, height: height),
                byRoundingCorners: [.topLeft, .bottomLeft],
                cornerRadii: CGSize(width: radius, height: radius)
            )
            context.addRect(CGRect(origin: .zero, size: size))
            context.addPath(shape.cgPath)
            context.clip(using: .evenOdd)
            for (offset, blur, opacity) in [(CGFloat(-10), CGFloat(22), CGFloat(0.34)), (-2, 6, 0.22)] {
                context.saveGState()
                context.setShadow(offset: CGSize(width: offset, height: 0), blur: blur,
                                  color: UIColor.black.withAlphaComponent(opacity).cgColor)
                context.addPath(shape.cgPath)
                context.setFillColor(UIColor.black.cgColor)
                context.fillPath()
                context.restoreGState()
            }
        }
    }
}
#endif
