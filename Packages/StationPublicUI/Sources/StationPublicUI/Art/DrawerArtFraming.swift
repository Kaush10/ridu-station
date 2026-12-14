import CoreGraphics
import StationCore

nonisolated enum DrawerArtFraming: Sendable {
    case agent(AgentArtFace?)
    case bangboo

    var cacheName: String {
        switch self {
        case .agent(let face?): "drawer:agent:\(face.x),\(face.y),\(face.w),\(face.top)"
        case .agent(nil): "drawer:agent"
        case .bangboo: "drawer:bangboo"
        }
    }

    func place(image: CGSize, frame: CGSize) -> CGRect? {
        guard [image.width, image.height, frame.width, frame.height].allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }

        // Leave the star and menu their 44-point targets plus the bezel and a gap.
        let actionInset: CGFloat = 60
        switch self {
        case .agent(let face):
            let portrait = CGSize(width: min(frame.width * 0.44, frame.height * 0.60), height: frame.height * 0.86)
            if let face, let rect = face.placement(image: image, in: portrait, role: .hero) {
                let centerX = min(frame.width * 0.74, frame.width - actionInset - face.w * rect.width / 2)
                return rect.offsetBy(dx: centerX - portrait.width / 2, dy: frame.height * 0.05)
            }
            return fit(image, in: frame, trailing: actionInset)
        case .bangboo:
            return fit(image, in: frame, trailing: 12)
        }
    }

    private func fit(_ image: CGSize, in frame: CGSize, trailing: CGFloat) -> CGRect? {
        let width = frame.width * 0.54 - trailing
        let scale = min(width / image.width, (frame.height - 32) / image.height)
        guard scale > 0 else { return nil }
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(x: frame.width - trailing - (width + size.width) / 2, y: (frame.height - size.height) / 2,
                      width: size.width, height: size.height)
    }
}
