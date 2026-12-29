import StationCore
import StationDesignKit
import SwiftUI

/// HoYoverse's own icon, fetched from its source and cached on disk, drawn in full colour.
/// With no art it draws nothing, never a stand-in glyph.
struct OfficialIcon: View, Equatable {
    let url: URL?
    let size: CGFloat

    var body: some View {
        PublicRemoteImage(url, fit: true, knownSize: CGSize(width: size, height: size))
    }
}

extension OfficialIcon {
    /// The sub-attribute replaces its parent: Miyabi shows Frost, not Ice.
    init(_ attribute: Attribute?, sub: CatalogAgent.SubAttribute? = nil, size: CGFloat) {
        self.init(url: attribute.flatMap { CodexArtwork.icon(for: $0, subAttribute: sub) }, size: size)
    }

    init(_ specialty: Specialty?, size: CGFloat) {
        self.init(url: specialty.flatMap(CodexArtwork.icon(for:)), size: size)
    }

    init(faction: String, size: CGFloat) {
        self.init(url: CodexArtwork.icon(forFaction: faction), size: size)
    }

    /// The decoded icon for UIKit-backed labels such as search tokens and menu items, which cannot load remote art.
    /// Nil until an `OfficialIcon` or `warm` has cached it.
    static func cachedImage(_ url: URL?) -> Image? {
        url.flatMap { PublicImageCache.shared.cachedImage(for: $0, maxPixelSize: menuPixels) }
            .map { Image(decorative: $0, scale: CGFloat(menuPixels) / 16).renderingMode(.original) }
    }

    static func warm(_ urls: [URL?], load: @MainActor (URL, Int) async -> Void = { url, pixels in
        _ = await PublicImageCache.shared.image(for: url, maxPixelSize: pixels)
    }) async {
        for case let url? in urls {
            // The cache may share the current load with a visible icon. Stop scheduling the rest.
            guard !Task.isCancelled else { return }
            await load(url, menuPixels)
        }
    }

    /// The bucket every icon of 21 pt or less decodes at on a 3× screen.
    private static let menuPixels = PublicImageCache.bucketedPixelSize(CGSize(width: 16, height: 16), scale: 3)
}

/// The flat round disc face, edge to edge in its circle. Missing or unreachable art leaves an empty recess.
struct DiscFace: View {
    let set: DiscSet
    var detail: DriveDiscCodexEntry?
    let size: CGFloat

    var body: some View {
        PublicRemoteImage(Self.url(for: set, detail: detail, size: size), fit: true,
                          knownSize: CGSize(width: size, height: size)) {
            Circle().fill(PublicColor.recess)
        }
        .clipShape(.circle)
        .accessibilityHidden(true)
    }

    /// Enka's 152 px face up to about 50 pt. Above that, the 512 px Fandom face once the drawer has resolved it.
    static func url(for set: DiscSet, detail: DriveDiscCodexEntry?, size: CGFloat) -> URL? {
        let resolved = CodexArtwork.discFace(for: set, detail: detail)
        return size <= 50 ? EnkaTables.bundled.discSetIconURL(id: set.id) ?? resolved : resolved
    }
}

extension Attribute {
    /// Sampled from the official icon. A sub-attribute replaces its parent. Lumiflux is approximate.
    static func tint(_ attribute: Attribute?, sub: CatalogAgent.SubAttribute? = nil) -> Color {
        sub.flatMap { AgentsStyle.sampledTint($0.rawValue) } ?? attribute.flatMap { AgentsStyle.sampledTint($0.rawValue) }
            ?? PublicColor.muted
    }

    var tint: Color { Self.tint(self) }
}
