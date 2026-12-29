#if os(iOS)
import CoreGraphics
import Metal
import QuartzCore
import SwiftUI
import Testing
import UIKit

func makeHostedWindow<Content: View>(rootView: Content, size: CGSize) -> UIWindow {
    let window: UIWindow
    if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
        window = UIWindow(windowScene: scene)
    } else {
        window = UIWindow()
    }
    window.frame = CGRect(origin: .zero, size: size)
    let host = UIHostingController(rootView: rootView)
    window.rootViewController = host
    window.makeKeyAndVisible()
    window.layoutIfNeeded()
    host.view.layoutIfNeeded()
    return window
}

func settleHosting(_ window: UIWindow) async throws {
    for _ in 0..<8 {
        try await Task.sleep(for: .milliseconds(40))
        window.setNeedsLayout()
        window.layoutIfNeeded()
    }
}

/// Package tests run without a window scene, where `drawHierarchy` returns false.
/// `CARenderer` composites the layer tree on the GPU in-process, backdrop blur included.
func renderedFrame(of window: UIWindow) throws -> CGImage {
    let width = Int(window.bounds.width), height = Int(window.bounds.height)
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                               height: height, mipmapped: false)
    description.usage = [.renderTarget, .shaderRead]
    description.storageMode = .shared
    let texture = try #require(device.makeTexture(descriptor: description))

    let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue])
    renderer.layer = window.layer
    renderer.bounds = window.bounds
    CATransaction.flush()
    renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
    renderer.addUpdate(renderer.bounds)
    renderer.render()
    renderer.endFrame()
    let fence = try #require(queue.makeCommandBuffer())
    fence.commit()
    fence.waitUntilCompleted()

    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    let context = try #require(CGContext(
        data: &bytes,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    ))
    return try #require(context.makeImage())
}

struct RGBAPixels {
    let width: Int
    let bytes: [UInt8]

    func alpha(atX x: Int, y: Int) -> UInt8 {
        bytes[(y * width + x) * 4 + 3]
    }

    func luminance(atX x: Int, y: Int) -> Double {
        let index = (y * width + x) * 4
        return 0.2126 * Double(bytes[index]) + 0.7152 * Double(bytes[index + 1]) + 0.0722 * Double(bytes[index + 2])
    }

    func flipped() -> RGBAPixels {
        let row = width * 4
        let starts = stride(from: bytes.count - row, through: 0, by: -row)
        return RGBAPixels(width: width, bytes: starts.flatMap { bytes[$0..<$0 + row] })
    }
}

func rgbaPixels(of image: CGImage) throws -> RGBAPixels {
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = try #require(CGContext(
        data: &bytes,
        width: image.width,
        height: image.height,
        bitsPerComponent: 8,
        bytesPerRow: image.width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return RGBAPixels(width: image.width, bytes: bytes)
}
#endif
