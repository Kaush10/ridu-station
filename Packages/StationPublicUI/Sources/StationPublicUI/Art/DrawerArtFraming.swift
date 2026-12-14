import CoreGraphics
import StationCore

nonisolated enum DrawerArtFraming: Sendable {
    case agent(AgentArtFace?)
    case bangboo
    case boss

    var cacheName: String {
        switch self {
        case .agent(let face?): "drawer:agent:\(face.x),\(face.y),\(face.w),\(face.top)"
        case .agent(nil): "drawer:agent"
        case .bangboo: "drawer:bangboo"
        case .boss: "drawer:boss"
        }
    }

    func place(image: CGSize, frame: CGSize) -> CGRect? {
        guard [image.width, image.height, frame.width, frame.height].allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }

        switch self {
        case .agent(let face):
            let actionInset: CGFloat = 60
            let portrait = CGSize(width: min(frame.width * 0.44, frame.height * 0.60), height: frame.height * 0.86)
            if let face, let rect = face.placement(image: image, in: portrait, role: .hero) {
                let centerX = min(frame.width * 0.74, frame.width - actionInset - face.w * rect.width / 2)
                return rect.offsetBy(dx: centerX - portrait.width / 2, dy: frame.height * 0.05)
            }
            return fit(image, in: frame, width: frame.width * 0.54 - actionInset, height: frame.height - 32, trailing: actionInset)
        case .bangboo:
            return fit(image, in: frame, width: frame.width * 0.58, height: frame.height - 16, trailing: 2)
        case .boss:
            let scale = min(frame.width * 0.64 / image.width, frame.height / image.height)
            let size = CGSize(width: image.width * scale, height: image.height * scale)
            return CGRect(x: frame.width - size.width, y: (frame.height - size.height) / 2,
                          width: size.width, height: size.height)
        }
    }

    private func fit(_ image: CGSize, in frame: CGSize, width: CGFloat, height: CGFloat, trailing: CGFloat) -> CGRect? {
        let scale = min(width / image.width, height / image.height)
        guard scale > 0 else { return nil }
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(x: frame.width - trailing - (width + size.width) / 2, y: (frame.height - size.height) / 2,
                      width: size.width, height: size.height)
    }
}
