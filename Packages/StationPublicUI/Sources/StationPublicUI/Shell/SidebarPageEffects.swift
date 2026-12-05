#if os(iOS)
import CoreImage
import StationDesignKit
import SwiftUI
import UIKit

@MainActor
final class SidebarPageCapture {
    weak var anchor: UIView?
    private let context = CIContext()

    func blurredPage() -> UIImage? {
        guard let window = anchor?.window, !window.bounds.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let bitmap = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        guard let source = CIImage(image: bitmap) else { return nil }
        let blurred = source.clampedToExtent().applyingGaussianBlur(sigma: 7).cropped(to: source.extent)
        return context.createCGImage(blurred, from: source.extent).map(UIImage.init(cgImage:))
    }
}

struct SidebarCaptureAnchor: UIViewRepresentable {
    let capture: SidebarPageCapture

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        capture.anchor = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}

struct SidebarPageEffects: View, Animatable {
    var progress: CGFloat
    let page: UIImage?
    let radius: CGFloat
    let showBlur: Bool
    let reduceMotion: Bool
    let displayScale: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        ZStack {
            if let page {
                Image(uiImage: page)
                    .resizable()
                    .opacity(reduceMotion ? (showBlur ? 1 : 0) : SidebarMotion.blurOpacity(at: progress))
            }
            PublicColor.black.opacity(0.32 * min(1, max(0, progress)))
            SidebarLeadingEdge(radius: radius, inset: 0.5 / displayScale)
                .stroke(PublicColor.white.opacity(0.09), lineWidth: 1 / displayScale)
                .opacity(min(1, max(0, progress)))
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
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
