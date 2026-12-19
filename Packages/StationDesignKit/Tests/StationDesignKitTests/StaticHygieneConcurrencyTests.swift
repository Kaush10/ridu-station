import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import Synchronization
import Testing
@testable import StationDesignKit

struct StaticHygieneConcurrencyTests {
    @Test func animatedFramesClampExtremeAndNonFiniteDelays() throws {
        #expect(PublicAnimatedFrames.clampedFrameDelay(nil) == PublicAnimatedFrames.defaultFrameDelay)
        #expect(PublicAnimatedFrames.clampedFrameDelay(Double.nan) == PublicAnimatedFrames.defaultFrameDelay)
        #expect(PublicAnimatedFrames.clampedFrameDelay(Double.infinity) == PublicAnimatedFrames.defaultFrameDelay)
        #expect(PublicAnimatedFrames.clampedFrameDelay(-Double.infinity) == PublicAnimatedFrames.defaultFrameDelay)
        #expect(PublicAnimatedFrames.clampedFrameDelay(true) == PublicAnimatedFrames.defaultFrameDelay)

        #expect(PublicAnimatedFrames.clampedFrameDelay(-5.0) == PublicAnimatedFrames.minFrameDelay)
        #expect(PublicAnimatedFrames.clampedFrameDelay(0.0) == PublicAnimatedFrames.minFrameDelay)
        #expect(PublicAnimatedFrames.clampedFrameDelay(0.005) == PublicAnimatedFrames.minFrameDelay)

        #expect(PublicAnimatedFrames.clampedFrameDelay(0.04) == 0.04)
        #expect(PublicAnimatedFrames.clampedFrameDelay(1.25) == 1.25)

        #expect(PublicAnimatedFrames.clampedFrameDelay(60.0) == PublicAnimatedFrames.maxFrameDelay)
        #expect(PublicAnimatedFrames.clampedFrameDelay(120.0) == PublicAnimatedFrames.maxFrameDelay)
        #expect(PublicAnimatedFrames.clampedFrameDelay(Double.greatestFiniteMagnitude) == PublicAnimatedFrames.maxFrameDelay)
        #expect(PublicAnimatedFrames.clampedFrameDelay(NSNumber(value: 9_999.0)) == PublicAnimatedFrames.maxFrameDelay)

        // End-to-end ImageIO GIF metadata test: extreme 600s frame delay must clamp to 60s, 0.01s to 0.02s.
        let gif = try makeGIF(delays: [600.0, 0.01])
        let source = try #require(CGImageSourceCreateWithData(gif as CFData, nil))
        #expect(PublicAnimatedFrames.delay(in: source, at: 0) == PublicAnimatedFrames.maxFrameDelay)
        #expect(PublicAnimatedFrames.delay(in: source, at: 1) == PublicAnimatedFrames.minFrameDelay)
    }

    #if DEBUG
    @Test func headTunerSynchronizesConcurrentReadsEditsAndObservation() async {
        let tuner = HeadTuner(storageKey: nil)
        let observedTuneChanges = Mutex(0)
        withObservationTracking {
            _ = tuner.tune
        } onChange: {
            observedTuneChanges.withLock { $0 += 1 }
        }
        tuner.pick(.latch)
        #expect(observedTuneChanges.withLock { $0 } == 1)
        #expect(tuner.tune == .latch)

        let observedSpeedChanges = Mutex(0)
        withObservationTracking {
            _ = tuner.speed
        } onChange: {
            observedSpeedChanges.withLock { $0 += 1 }
        }
        tuner.speed = 0.25
        #expect(observedSpeedChanges.withLock { $0 } == 1)
        #expect(tuner.speed == 0.25)

        let observedPanelChanges = Mutex(0)
        withObservationTracking {
            _ = tuner.panel
        } onChange: {
            observedPanelChanges.withLock { $0 += 1 }
        }
        tuner.panel = .open
        #expect(observedPanelChanges.withLock { $0 } == 1)
        #expect(tuner.panel == .open)

        // Exercise concurrent nonisolated readers and writers across worker tasks.
        await withTaskGroup(of: Void.self) { group in
            for worker in 0..<8 {
                group.addTask {
                    await Task.detached {
                        let presets = HeadTune.presets
                        for step in 0..<40 {
                            if (worker + step).isMultiple(of: 3) {
                                tuner.edit { $0.response = 0.25 + Double(step % 10) * 0.02 }
                            } else if step.isMultiple(of: 2) {
                                tuner.pick(presets[(worker + step) % presets.count])
                            } else {
                                tuner.speed = step.isMultiple(of: 2) ? 1.0 : 0.25
                                tuner.panel = step.isMultiple(of: 2) ? .mini : .closed
                            }
                            let snapshot = tuner.tune
                            #expect(snapshot.response > 0)
                            #expect(tuner.speed > 0)
                        }
                    }.value
                }
            }
        }

        // Persistence round-trip with a unique temporary defaults key.
        let tempKey = "station.headTune.test.\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: tempKey) }
        let writer = HeadTuner(storageKey: tempKey)
        writer.edit { $0.response = 0.52 }
        #expect(writer.tune.preset.hasSuffix("*"))

        let reader = HeadTuner(storageKey: tempKey)
        #expect(reader.tune.response == 0.52)
        #expect(reader.tune.preset == writer.tune.preset)
    }
    #endif

    @Test func crtGlassAndHeadTuneEliminateForceUnwrappedSRGBAndUncheckedLocking() throws {
        let sources = PublicBoundaryTests.packageRoot.appending(path: "Sources/StationDesignKit")
        let crtGlass = try String(contentsOf: sources.appending(path: "CRTGlass.swift"), encoding: .utf8)
        let headTune = try String(contentsOf: sources.appending(path: "PublicHeadTune.swift"), encoding: .utf8)

        #expect(!crtGlass.contains("CGColorSpace(name: CGColorSpace.sRGB)!"))
        #expect(!crtGlass.contains("private let lock = NSLock()"))
        #expect(!headTune.contains("@unchecked Sendable"))
    }

    private func makeGIF(delays: [Double]) throws -> Data {
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, "com.compuserve.gif" as CFString, delays.count, nil)
        )
        let context = try #require(CGContext(
            data: nil,
            width: 4,
            height: 4,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        for delay in delays {
            let frame = try #require(context.makeImage())
            let properties: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFUnclampedDelayTime: delay,
                    kCGImagePropertyGIFDelayTime: delay,
                ],
            ]
            CGImageDestinationAddImage(destination, frame, properties as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
