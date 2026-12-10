import Foundation

public nonisolated struct AgentArtFace: Hashable, Codable, Sendable {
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

    public nonisolated enum Role: Sendable {
        case card, icon, hero

        fileprivate func framing(height: CGFloat) -> Framing {
            switch self {
            case .card: Framing(center: 0.25, faceWidth: 0.29, limit: 0.36, margin: max(5, 0.03 * height))
            case .icon: Framing(center: 0.50, faceWidth: 0.46, limit: 0.56, margin: -0.12 * height)
            case .hero: Framing(center: 0.34, faceWidth: 0.30, limit: 0.42, margin: max(5, 0.04 * height))
            }
        }
    }

    fileprivate nonisolated struct Framing: Sendable {
        let center: CGFloat
        let faceWidth: CGFloat
        let limit: CGFloat
        let margin: CGFloat

        func mixed(with other: Framing, by progress: CGFloat) -> Framing {
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * progress }
            return Framing(center: mix(center, other.center), faceWidth: mix(faceWidth, other.faceWidth),
                           limit: mix(limit, other.limit), margin: mix(margin, other.margin))
        }
    }

    public func placement(image: CGSize, in frame: CGSize, role: Role) -> CGRect? {
        placement(image: image, in: frame, framing: role.framing(height: frame.height))
    }

    /// Runs every role value from `from` to `to`, so a frame morphing between roles keeps the whole face at each step.
    public func placement(image: CGSize, in frame: CGSize, from: Role, to: Role, progress: Double) -> CGRect? {
        let progress = progress.isFinite ? min(max(progress, 0), 1) : 0
        let framing = from.framing(height: frame.height).mixed(with: to.framing(height: frame.height), by: progress)
        return placement(image: image, in: frame, framing: framing)
    }

    private func placement(image: CGSize, in frame: CGSize, framing: Framing) -> CGRect? {
        guard [image.width, image.height, frame.width, frame.height].allSatisfy({ $0.isFinite && $0 > 0 }),
              (0...1).contains(x), (0...1).contains(y), (0...y).contains(top), w > 0, w <= 1
        else { return nil }

        let margin = framing.margin
        let faceLimit = framing.limit * frame.height
        guard margin <= faceLimit else { return nil }
        let faceWidth = w * image.width
        let headHeight = (y - top) * image.height
        let desiredScale = framing.faceWidth * min(frame.width, frame.height) / faceWidth
        let scale = headHeight > 0 ? min(desiredScale, (faceLimit - margin) / headHeight) : desiredScale
        let centerY = max(framing.center * frame.height, margin + headHeight * scale)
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
