#if os(iOS)
import StationDesignKit
import SwiftUI
import UIKit

struct SidebarPageMotion: ViewModifier {
    @Environment(\.displayScale) private var displayScale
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
            .overlay(alignment: .topLeading) {
                PublicColor.black.opacity(0.32 * progress)
                    .overlay {
                        SidebarLeadingEdge(radius: radius, inset: 0.5 / displayScale)
                            .stroke(PublicColor.white.opacity(0.09), lineWidth: 1 / displayScale)
                            .opacity(progress)
                    }
                    .frame(height: height)
                    .offset(y: -top)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            .clipShape(SidebarPageClip(radius: radius, top: top, bottom: bottom, enabled: presentsSidebar))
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
