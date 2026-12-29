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

nonisolated struct ArtworkSettings: Codable, Equatable, Sendable {
    var crops: [String: ArtworkCrop] = [:]

    func groupDefault(for slot: ArtworkSlot, defaults: ArtworkSettings = ArtworkSettings()) -> ArtworkCrop {
        crops[slot.group] ?? defaults.crops[slot.group] ?? ArtworkCrop()
    }

    func crop(for slot: ArtworkSlot, progress: Double = 0, defaults: ArtworkSettings = ArtworkSettings()) -> ArtworkCrop {
        // The Lab exports absolute adjustments to the automatic crop. Never apply one on top of another.
        let start = crops[slot.key] ?? defaults.crops[slot.key] ?? groupDefault(for: slot, defaults: defaults)
        guard slot.surface == .gallery, progress > 0 else { return start }
        let end = crop(for: ArtworkSlot(slot.kind, .list, slot.id), defaults: defaults)
        return progress >= 1 ? end : start.blended(to: end, progress: progress)
    }
}

@MainActor extension ArtworkSettings {
    /// Reads the package bundle on the main actor, where SwiftPM's generated `Bundle.module` lives under the
    /// package's default isolation.
    static let bundled: ArtworkSettings = {
        guard let url = Bundle.module.url(forResource: "ArtworkFraming", withExtension: "json", subdirectory: "Bundled"),
              let data = try? Data(contentsOf: url),
              let settings = try? JSONDecoder().decode(ArtworkSettings.self, from: data) else {
            assertionFailure("Missing or invalid bundled artwork framing")
            return ArtworkSettings()
        }
        return settings
    }()
}

#if DEBUG
@Observable final class ArtworkLabStore {
    static let shared = ArtworkLabStore()
    private let key = "lab.artworkFraming.v1"
    private(set) var settings: ArtworkSettings

    private init() {
        let saved = UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(ArtworkSettings.self, from: $0) } ?? ArtworkSettings()
        // Leave only unpublished changes in Copy edits, including work on other kinds of art.
        settings = ArtworkSettings(crops: saved.crops.filter { ArtworkSettings.bundled.crops[$0.key] != $0.value })
        if settings != saved { persist() }
    }

    func save(_ crop: ArtworkCrop?, for key: String) {
        settings.crops[key] = crop
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: key)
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
    var knownSize: CGSize? = nil
    let place: PublicFramedImage<Placeholder>.Place
    @ViewBuilder let placeholder: () -> Placeholder
    #if DEBUG
    @Environment(\.artworkPreview) private var preview
    @Environment(\.adjustingArtwork) private var adjusting
    #endif

    var body: some View {
        #if DEBUG
        let crop = preview ?? ArtworkLabStore.shared.settings.crop(for: slot, progress: progress, defaults: .bundled)
        let live = adjusting || (progress > 0 && progress < 1)
        #else
        let crop = ArtworkSettings.bundled.crop(for: slot, progress: progress)
        let live = progress > 0 && progress < 1
        #endif
        let key = live || crop == ArtworkCrop() ? framing : "\(framing):\(crop.scale),\(crop.x),\(crop.y)"
        PublicFramedImage(url, framing: key, live: live, fade: fade, knownSize: knownSize) { [place] image, frame in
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
