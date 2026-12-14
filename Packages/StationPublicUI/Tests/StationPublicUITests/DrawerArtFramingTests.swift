import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct DrawerArtFramingTests {
    @Test(arguments: [CGFloat(280), 334, 398, 600])
    func portraitsKeepHeadroomAndClearTheTrailingActions(width: CGFloat) throws {
        let portraits = [
            ("Yuzuha", CGSize(width: 1264, height: 2440)),
            ("Anby", CGSize(width: 1268, height: 1716)),
            ("Miyabi", CGSize(width: 1516, height: 2128)),
            ("Pyrois", CGSize(width: 2128, height: 2008)),
        ]
        for (name, image) in portraits {
            let face = try #require(PublicCatalog.bundled.agent(named: name)?.artFace)
            for height: CGFloat in [208, 236, 232] {
                let frame = CGSize(width: width, height: height)
                let rect = try #require(DrawerArtFraming.agent(face).place(image: image, frame: frame))
                let center = CGPoint(x: rect.minX + face.x * rect.width, y: rect.minY + face.y * rect.height)
                let faceWidth = face.w * rect.width
                #expect(rect.minY + face.top * rect.height >= 16)
                #expect(center.x >= width * 0.65)
                #expect(center.x + faceWidth / 2 <= width - 56)
                #expect(center.y >= height * 0.28)
                #expect(center.y <= height * 0.42)
                #expect(faceWidth >= 24)
                #expect(rect.maxY >= height)
            }
        }
    }

    @Test func unmeasuredAgentsFitBelowTheTopEdgeAndBesideTheActions() throws {
        let image = CGSize(width: 1264, height: 2440)
        let frame = CGSize(width: 334, height: 208)
        let rect = try #require(DrawerArtFraming.agent(nil).place(image: image, frame: frame))
        #expect(rect.minY >= 12)
        #expect(rect.maxY <= frame.height - 12)
        #expect(rect.maxX <= frame.width - 48)
    }

    @Test(arguments: [CGSize(width: 512, height: 512), CGSize(width: 320, height: 640), CGSize(width: 600, height: 360)])
    func bangboosFitInsideTheHero(image: CGSize) throws {
        for width: CGFloat in [280, 398, 600] {
            let frame = CGSize(width: width, height: 232)
            let rect = try #require(DrawerArtFraming.bangboo.place(image: image, frame: frame))
            #expect(abs(rect.width / rect.height - image.width / image.height) < 0.001)
            #expect(rect.height >= 215 || rect.width >= width * 0.57)
            #expect(rect.minY >= 8)
            #expect(rect.maxY <= frame.height - 8)
            #expect(rect.minX >= width * 0.41)
            #expect(rect.maxX <= width - 1)
        }
    }

    @Test(arguments: [CGSize(width: 460, height: 460), CGSize(width: 320, height: 640), CGSize(width: 720, height: 360)])
    func bossesFitTheEnclosedDisplay(image: CGSize) throws {
        for width: CGFloat in [280, 370, 408, 600] {
            let frame = CGSize(width: width, height: 248)
            let rect = try #require(DrawerArtFraming.boss.place(image: image, frame: frame))
            #expect(abs(rect.width / rect.height - image.width / image.height) < 0.001)
            #expect(rect.minY >= -0.001)
            #expect(rect.maxY <= frame.height + 0.001)
            #expect(rect.midX > width * 0.62)
            #expect(abs(rect.maxX - width) < 0.001)
        }
    }
}
