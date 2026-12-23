#if os(iOS)
import CoreGraphics
import Foundation
import StationCore
import SwiftUI
import Testing
import UIKit
@testable import StationPublicUI

@Suite(.serialized)
struct WidgetHubTests {
    @Test func aClockTickKeepsTheHubsPresetArtWithoutReadingItAgain() async throws {
        try await expectArtToOutliveItsFile { WidgetHub(library: $0) }
    }

    @Test func aClockTickKeepsTheHandoffsPresetArtWithoutReadingItAgain() async throws {
        try await expectArtToOutliveItsFile { WidgetHandoff(library: $0) }
    }

    private func expectArtToOutliveItsFile<Screen: View>(_ screen: (WidgetLibrary) -> Screen) async throws {
        let station = try await openScene(.today)
        let library = WidgetLibrary(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: library.folder) }
        let uid = try #require(station.inputs.uid)
        var preset = StationPreset(uid: uid, name: "Daily")
        preset.art = .photo
        preset.frame = .bleed
        try library.save(preset, image: magentaImage())

        let window = makeHostedWindow(rootView: screen(library).environment(station),
                                      size: CGSize(width: 402, height: 874))
        defer { window.isHidden = true }
        var shown = 0
        for _ in 0..<10 where shown < 200 {
            try await settleHosting(window)
            shown = try magentaPixels(in: window)
        }
        try #require(shown >= 200)

        for file in try FileManager.default.contentsOfDirectory(at: library.folder, includingPropertiesForKeys: nil)
        where file.pathExtension == "jpg" {
            try FileManager.default.removeItem(at: file)
        }
        station.inputs.now = station.inputs.now.addingTimeInterval(60)
        try await settleHosting(window)

        #expect(try magentaPixels(in: window) > shown / 2)
    }

    private func magentaImage() throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 340, height: 160, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 1, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 340, height: 160))
        return try #require(context.makeImage())
    }

    private func magentaPixels(in window: UIWindow) throws -> Int {
        let bytes = try rgbaPixels(of: renderedFrame(of: window)).bytes
        return stride(from: 0, to: bytes.count, by: 4).count { bytes[$0] > 90 && bytes[$0 + 1] < 50 && bytes[$0 + 2] > 90 }
    }
}
#endif
