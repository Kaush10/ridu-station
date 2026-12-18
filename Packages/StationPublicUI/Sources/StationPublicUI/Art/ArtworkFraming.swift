import StationCore
import StationDesignKit
import SwiftUI

nonisolated enum ArtworkKind: String, CaseIterable, Sendable {
    case agent, bangboo, boss
}

nonisolated enum ArtworkSurface: String, CaseIterable, Sendable {
    case drawer, tv, gallery, list
}

nonisolated struct ArtworkSlot: Hashable, Sendable {
    let kind: ArtworkKind
    let surface: ArtworkSurface
    let id: String

    init(_ kind: ArtworkKind, _ surface: ArtworkSurface, _ id: String) {
        self.kind = kind
        self.surface = surface
        self.id = id
    }

    var group: String { "\(kind.rawValue).\(surface.rawValue)" }
    var key: String { "\(group)/\(id)" }
}

/// Applied after the game's automatic face placement. Translation is a fraction of the viewport,
/// so a crop made on a Max also works on a smaller phone.
nonisolated struct ArtworkCrop: Codable, Equatable, Sendable {
    var scale: CGFloat = 1
    var x: CGFloat = 0
    var y: CGFloat = 0

    func place(_ rect: CGRect, in frame: CGSize) -> CGRect {
        CGRect(x: rect.minX * scale + frame.width * ((1 - scale) / 2 + x),
               y: rect.minY * scale + frame.height * ((1 - scale) / 2 + y),
               width: rect.width * scale, height: rect.height * scale)
    }

    func moving(by delta: CGSize, zoom: CGFloat, around anchor: CGPoint) -> Self {
        let next = min(4, max(0.25, scale * zoom))
        let ratio = next / scale
        func offset(_ value: CGFloat, _ point: CGFloat, _ shift: CGFloat) -> CGFloat {
            min(2, max(-2, value * ratio + (point - 0.5) * (1 - ratio) + shift))
        }
        return ArtworkCrop(scale: next, x: offset(x, anchor.x, delta.width), y: offset(y, anchor.y, delta.height))
    }

    func blended(to other: Self, progress: Double) -> Self {
        ArtworkCrop(scale: scale + (other.scale - scale) * progress,
                    x: x + (other.x - x) * progress, y: y + (other.y - y) * progress)
    }
}

nonisolated struct ArtworkSettings: Codable, Equatable {
    var crops: [String: ArtworkCrop] = [:]

    func crop(for slot: ArtworkSlot, progress: Double = 0) -> ArtworkCrop {
        let start = crops[slot.key] ?? crops[slot.group] ?? ArtworkCrop()
        guard slot.surface == .gallery, progress > 0 else { return start }
        let end = crop(for: ArtworkSlot(slot.kind, .list, slot.id))
        return progress >= 1 ? end : start.blended(to: end, progress: progress)
    }
}

#if DEBUG
@Observable final class ArtworkLabStore {
    static let shared = ArtworkLabStore()
    private let key = "lab.artworkFraming.v1"
    private(set) var settings: ArtworkSettings

    private init() {
        settings = UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(ArtworkSettings.self, from: $0) } ?? ArtworkSettings()
    }

    func save(_ crop: ArtworkCrop?, for key: String) {
        settings.crops[key] = crop
        UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: self.key)
    }
}

extension EnvironmentValues {
    @Entry var artworkPreview: ArtworkCrop?
    @Entry var adjustingArtwork = false
}
#endif

struct FramedArtwork<Placeholder: View>: View {
    let url: URL?
    let slot: ArtworkSlot
    let framing: String
    var progress: Double = 0
    var fade: PublicEdgeFade?
    let place: PublicFramedImage<Placeholder>.Place
    @ViewBuilder let placeholder: () -> Placeholder
    #if DEBUG
    @Environment(\.artworkPreview) private var preview
    @Environment(\.adjustingArtwork) private var adjusting
    #endif

    var body: some View {
        #if DEBUG
        let crop = preview ?? ArtworkLabStore.shared.settings.crop(for: slot, progress: progress)
        let live = adjusting || (progress > 0 && progress < 1)
        #else
        let crop = ArtworkCrop()
        let live = progress > 0 && progress < 1
        #endif
        let key = live || crop == ArtworkCrop() ? framing : "\(framing):\(crop.scale),\(crop.x),\(crop.y)"
        PublicFramedImage(url, framing: key, live: live, fade: fade) { [place] image, frame in
            place(image, frame).map { crop.place($0, in: frame) }
        } placeholder: {
            placeholder()
        }
    }
}

extension DrawerArtFraming {
    var kind: ArtworkKind {
        switch self {
        case .agent: .agent
        case .bangboo: .bangboo
        case .boss: .boss
        }
    }
}
