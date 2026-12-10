import CoreGraphics
import StationCore

/// A7: one face box measured on `agent.portrait` places the portrait in any frame from the frame's role.
nonisolated struct AgentArtFraming: Hashable, Sendable {
    enum Role: Hashable, Sendable {
        case tile, avatar, hero
        /// The Gallery ↔ Ledger morph, from the tile role at 0 to the avatar role at 1.
        case morph(Double)
    }

    let face: AgentArtFace
    let role: Role

    /// Nil for a face box no frame can place, so the caller shows the A9 monogram instead.
    init?(_ face: AgentArtFace?, role: Role) {
        guard let face, face.placement(image: CGSize(width: 1, height: 1), in: CGSize(width: 100, height: 100),
                                       role: .card) != nil else { return nil }
        self.face = face
        switch role {
        case .morph(let progress) where !(progress > 0): self.role = .tile
        case .morph(let progress) where progress >= 1: self.role = .avatar
        default: self.role = role
        }
    }

    /// The portrait's rect in frame coordinates. Clip the frame to it.
    func place(image: CGSize, frame: CGSize) -> CGRect? {
        switch role {
        case .tile: face.placement(image: image, in: frame, role: .card)
        case .avatar: face.placement(image: image, in: frame, role: .icon)
        case .hero: face.placement(image: image, in: frame, role: .hero)
        case .morph(let progress): face.placement(image: image, in: frame, from: .card, to: .icon, progress: progress)
        }
    }

    /// A mid-morph frame changes on every animation step, so it draws the decoded portrait instead of a cached crop.
    var isMorphing: Bool {
        if case .morph = role { true } else { false }
    }

    /// Names the placement in the image cache, so two roles or two face boxes at one frame size never share a crop.
    var cacheName: String {
        "a7:\(role):\(face.x),\(face.y),\(face.w),\(face.top)"
    }
}
