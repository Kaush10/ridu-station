import Foundation
import ImageIO
import StationCore
import StationDesignKit
import SwiftUI
import Synchronization
import WidgetKit

nonisolated public struct WidgetLibrary: Sendable {
    private struct PortraitStamp: Equatable, Sendable {
        let dev: dev_t
        let ino: ino_t
        let mtimeSec: Int
        let mtimeNsec: Int
        let ctimeSec: Int
        let ctimeNsec: Int
        let size: off_t

        static func of(_ url: URL) -> Self? {
            var info = stat()
            guard stat(url.path, &info) == 0 else { return nil }
            return Self(dev: info.st_dev, ino: info.st_ino,
                        mtimeSec: info.st_mtimespec.tv_sec, mtimeNsec: info.st_mtimespec.tv_nsec,
                        ctimeSec: info.st_ctimespec.tv_sec, ctimeNsec: info.st_ctimespec.tv_nsec,
                        size: info.st_size)
        }
    }

    private struct CachedPortrait: @unchecked Sendable {
        let path: String
        let stamp: PortraitStamp
        let name: String
        let image: CGImage
    }

    private static let livePortraitCache = Mutex<CachedPortrait?>(nil)

    public static let storageMaxPixelSize = 960
    public static let livePortraitMaxPixelSize = 420
    public static let watchArtMaxPixelSize = 92
    public static let hubPreviewMaxPixelSize = 280

    public let folder: URL

    public init(folder: URL = StationPublicStore.location(in: .main).folder) {
        self.folder = folder
    }

    private var index: URL { folder.appending(path: "widget-presets.json") }
    private func artwork(_ id: UUID) -> URL { folder.appending(path: "widget-\(id).jpg") }

    public var presets: [StationPreset] {
        guard let data = try? Data(contentsOf: index) else { return [] }
        return (try? JSONDecoder().decode([StationPreset].self, from: data)) ?? []
    }

    #if RIDU_PAID_PASS
    private var grants: URL { folder.appending(path: "station-collections.json") }

    public var verified: Set<String> {
        guard let data = try? Data(contentsOf: grants) else { return [] }
        return (try? JSONDecoder().decode(Set<String>.self, from: data)) ?? []
    }

    func publish(_ ids: Set<String>) throws {
        guard ids != verified else { return }
        try write(JSONEncoder().encode(ids), to: grants)
        WidgetCenter.shared.reloadAllTimelines()
    }

    #else
    // An earlier installation may have cached access in the shared container.
    private var verified: Set<String> { [] }
    #endif

    public func resolve(id: UUID?, uid: GameUID?, kind: PublicWidgetKind) -> StationPreset? {
        guard let id, let uid,
              let preset = presets.first(where: { $0.id == id && $0.uid == uid && $0.kind == kind }) else { return nil }
        return preset.resolved(for: StationCraft(verified: verified))
    }

    func save(_ preset: StationPreset, image: CGImage?) throws {
        var list = presets
        let previous = list.firstIndex { $0.id == preset.id }
        let priorKind = previous.map { list[$0].kind }
        if let previous { list[previous] = preset }
        else { list.append(preset) }
        if let image, preset.art != .hardware {
            let bounded = PublicImageCache.downsample(image, maxPixelSize: Self.storageMaxPixelSize) ?? image
            let data = try jpeg(bounded, quality: 0.85)
            try write(data, to: artwork(preset.id))
        }
        try write(JSONEncoder().encode(list), to: index)
        if image == nil || preset.art == .hardware { try? FileManager.default.removeItem(at: artwork(preset.id)) }
        if let priorKind, priorKind != preset.kind { WidgetCenter.shared.reloadTimelines(ofKind: priorKind.rawValue) }
        WidgetCenter.shared.reloadTimelines(ofKind: preset.kind.rawValue)
    }

    private func jpeg(_ image: CGImage, quality: Double) throws -> Data {
        let data = NSMutableData()
        guard let encoder = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(encoder, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(encoder) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }

    /// Only official agent artwork may travel to the Watch. Never send a photo or a boss.
    func watchArt(for uid: GameUID) -> Data? {
        guard let preset = presets.first(where: {
            $0.uid == uid && $0.kind == .station && $0.frame != .stock && ($0.art == .mindscape || $0.art == .portrait)
        }), let small = PublicImageCache.downsample(at: artwork(preset.id), maxPixelSize: Self.watchArtMaxPixelSize) else {
            return nil
        }
        return try? jpeg(small, quality: 0.46)
    }

    func remove(_ preset: StationPreset) throws {
        try write(JSONEncoder().encode(presets.filter { $0.id != preset.id }), to: index)
        try? FileManager.default.removeItem(at: artwork(preset.id))
        WidgetCenter.shared.reloadTimelines(ofKind: preset.kind.rawValue)
    }

    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    public func image(for preset: StationPreset?, maxPixelSize: Int = storageMaxPixelSize) -> CGImage? {
        guard let preset, preset.art != .hardware, maxPixelSize > 0 else { return nil }
        return PublicImageCache.downsample(at: artwork(preset.id), maxPixelSize: maxPixelSize)
    }

    @concurrent func loadImage(for preset: StationPreset, maxPixelSize: Int) async -> CGImage? {
        image(for: preset, maxPixelSize: maxPixelSize)
    }

    @concurrent func loadPresets() async -> [StationPreset] {
        presets
    }

    public func image(for preset: StationPreset?, size: PublicWidgetSize) -> CGImage? {
        let maxPixels = size.backdropMaxPixelSize
        guard let preset, preset.frame != .stock, maxPixels > 0 else { return nil }
        return image(for: preset, maxPixelSize: maxPixels)
    }

    public static func decode(_ data: Data, maxPixelSize: Int = storageMaxPixelSize) -> CGImage? {
        guard maxPixelSize > 0 else { return nil }
        return PublicImageCache.downsample(data, maxPixelSize: maxPixelSize)
    }

    private struct LivePortrait: Codable {
        let name: String
        let bytes: Data
    }

    private var portrait: URL { folder.appending(path: "live-assault.json") }

    public func livePortrait(for trial: PublicWidgetSnapshot.Trial?) -> CGImage? {
        guard let name = trial?.name else { return nil }
        let url = portrait
        guard let stamp = PortraitStamp.of(url) else { return nil }
        let path = url.path
        if let hit = Self.livePortraitCache.withLock({ entry -> CGImage? in
            guard let entry, entry.path == path, entry.stamp == stamp, entry.name == name else { return nil }
            return entry.image
        }) {
            return hit
        }
        guard let data = try? Data(contentsOf: url),
              let cached = try? JSONDecoder().decode(LivePortrait.self, from: data),
              cached.name == name,
              let image = PublicImageCache.downsample(cached.bytes, maxPixelSize: Self.livePortraitMaxPixelSize)
        else { return nil }
        Self.livePortraitCache.withLock { $0 = CachedPortrait(path: path, stamp: stamp, name: name, image: image) }
        return image
    }

    public func preparePortrait(for trial: PublicWidgetSnapshot.Trial?, in catalog: PublicCatalog) async {
        guard let name = trial?.name, let url = catalog.bossPortrait(named: name), livePortrait(for: trial) == nil,
              let image = await PublicArtRecovery.shared.load(url, fetch: {
                  await PublicImageCache.shared.image(for: url, maxPixelSize: Self.livePortraitMaxPixelSize)
              }, onFailure: {}), !Task.isCancelled else { return }
        try? cachePortrait(image, for: trial)
    }

    func cachePortrait(_ image: CGImage, for trial: PublicWidgetSnapshot.Trial?) throws {
        guard let name = trial?.name else { return }
        let bounded = PublicImageCache.downsample(image, maxPixelSize: Self.livePortraitMaxPixelSize) ?? image
        guard let bytes = PublicImageCache.pngData(from: bounded) else { return }
        try write(JSONEncoder().encode(LivePortrait(name: name, bytes: bytes)), to: portrait)
    }
}
