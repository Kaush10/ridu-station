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
        let closing = motion.isSettling && progress == 0
        content
            .clipShape(SidebarPageClip(radius: radius, top: top, bottom: bottom, enabled: presentsSidebar))
            .overlay(alignment: .topLeading) {
                ZStack {
                    SidebarPageBackdrop(progress: progress, presented: presentsSidebar, foreground: scenePhase == .active,
                                        radius: radius, closing: closing)
                        .transaction { if closing { $0.animation = nil } }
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
                let targetHeight = height, targetRadius = radius
                let rendered = await Task.detached(priority: .utility) {
                    SidebarPageShadow.renderCGImage(height: targetHeight, radius: targetRadius)
                }.value
                guard !Task.isCancelled else { return }
                shadow = rendered.map { UIImage(cgImage: $0, scale: 1, orientation: .up) }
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
    let closing: Bool

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let fraction = SidebarBlurPresentation.fraction(progress: progress, presented: presented, foreground: foreground)
        if fraction != nil || (closing && foreground) {
            SidebarBackdropEffect(fraction: closing ? 0 : (fraction ?? 0), radius: radius)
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
    #if DEBUG
    /// XCUITest waits 60 s for quiescence whenever a paused `UIViewPropertyAnimator` stays active on a visible window.
    /// UI tests opt into a static blur effect so the GPU backdrop pass still runs without blocking XCUITest idle checks.
    private static let usesStaticBackdrop = UserDefaults.standard.bool(forKey: "SidebarStaticBackdrop")
    #endif
    private var animator: UIViewPropertyAnimator?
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
        effect = nil
    }

    private func updateEffect() {
        guard window != nil else { return }
        #if DEBUG
        if Self.usesStaticBackdrop {
            let wantsBlur = fraction > 0
            if wantsBlur, effect == nil {
                effect = UIBlurEffect(style: SidebarBlurPresentation.style)
            } else if !wantsBlur, effect != nil {
                effect = nil
            }
            return
        }
        #endif
        // Release the scrubbed blur to UIKit during the close. The incoming page can lay out
        // without a SwiftUI-to-UIKit update for every frame of the spring.
        if fraction == 0 {
            guard let animator, animator.state == .active, !animator.isReversed else { return }
            animator.isReversed = true
            animator.startAnimation()
            return
        }
        if animator?.isReversed == true { resetEffect() }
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
    nonisolated static let margin: CGFloat = 160

    static func render(height: CGFloat, radius: CGFloat) -> UIImage? {
        renderCGImage(height: height, radius: radius).map { UIImage(cgImage: $0, scale: 1, orientation: .up) }
    }

    nonisolated static func renderCGImage(height: CGFloat, radius: CGFloat) -> CGImage? {
        guard height > 0 else { return nil }
        let width = Int((margin + radius + 1).rounded(.up))
        let pixelHeight = Int(height.rounded(.up))
        guard width > 0, pixelHeight > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: pixelHeight, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // Flip to top-left origin so the rounded-left-edge path matches UIKit coordinates identically.
        context.translateBy(x: 0, y: CGFloat(pixelHeight))
        context.scaleBy(x: 1, y: -1)
        let r = min(max(0, radius), min(240, height / 2))
        let rect = CGRect(x: margin, y: 0, width: 480, height: height)
        let shape = CGMutablePath()
        shape.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        shape.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        shape.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        shape.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        if r > 0 {
            shape.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY),
                         tangent2End: CGPoint(x: rect.minX, y: rect.maxY - r), radius: r)
            shape.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
            shape.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY),
                         tangent2End: CGPoint(x: rect.minX + r, y: rect.minY), radius: r)
        } else {
            shape.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        }
        shape.closeSubpath()

        context.addRect(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(pixelHeight)))
        context.addPath(shape)
        context.clip(using: .evenOdd)
        let black = CGColor(colorSpace: space, components: [0, 0, 0, 1])!
        for (offset, blur, opacity) in [(CGFloat(-10), CGFloat(22), CGFloat(0.34)), (-2, 6, 0.22)] {
            context.saveGState()
            let shadowColor = CGColor(colorSpace: space, components: [0, 0, 0, opacity])!
            context.setShadow(offset: CGSize(width: offset, height: 0), blur: blur, color: shadowColor)
            context.addPath(shape)
            context.setFillColor(black)
            context.fillPath()
            context.restoreGState()
        }
        return context.makeImage()
    }
}
#endif
