import Foundation

public struct AgentArtFace: Hashable, Codable, Sendable {
    public let x: Double
    public let y: Double
    public let w: Double
    public let top: Double

    public init(x: Double, y: Double, w: Double, top: Double) {
        self.x = x
        self.y = y
        self.w = w
        self.top = top
    }

    public enum Role: Sendable {
        case card, icon, hero

        fileprivate var framing: (center: Double, faceWidth: Double, limit: Double, margin: Double) {
            switch self {
            case .card: (0.25, 0.29, 0.36, 0.03)
            case .icon: (0.50, 0.46, 0.56, -0.12)
            case .hero: (0.34, 0.30, 0.42, 0.04)
            }
        }
    }

    public func placement(image: CGSize, in frame: CGSize, role: Role) -> CGRect? {
        guard [image.width, image.height, frame.width, frame.height].allSatisfy({ $0.isFinite && $0 > 0 }),
              (0...1).contains(x), (0...1).contains(y), (0...y).contains(top), w > 0, w <= 1
        else { return nil }

        let tuning = role.framing
        let margin = role == .icon ? tuning.margin * frame.height : max(5, tuning.margin * frame.height)
        let faceLimit = tuning.limit * frame.height
        guard margin <= faceLimit else { return nil }
        let faceWidth = w * image.width
        let headHeight = (y - top) * image.height
        let desiredScale = tuning.faceWidth * min(frame.width, frame.height) / faceWidth
        let scale = headHeight > 0 ? min(desiredScale, (faceLimit - margin) / headHeight) : desiredScale
        let centerY = max(tuning.center * frame.height, margin + headHeight * scale)
        let width = image.width * scale
        let height = image.height * scale
        guard scale > 0, width.isFinite, height.isFinite else { return nil }
        return CGRect(x: 0.5 * frame.width - x * width, y: centerY - y * height, width: width, height: height)
    }
}

extension PublicCatalog {
    public func artFace(for id: AgentID) -> AgentArtFace? {
        agent(id)?.artFace ?? Self.bundled.agent(id)?.artFace
    }
}
