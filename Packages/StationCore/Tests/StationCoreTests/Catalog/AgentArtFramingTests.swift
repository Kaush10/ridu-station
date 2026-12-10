import Foundation
import StationCore
import Testing

struct AgentArtFramingTests {
    @Test func facePlacementRunsInSendableFramingClosure() throws {
        let face = AgentArtFace(x: 0.5, y: 0.25, w: 0.5, top: 0.25)
        let role = AgentArtFace.Role.card
        let place: @Sendable (CGSize, CGSize) -> CGRect? = { image, frame in
            face.placement(image: image, in: frame, role: role)
        }

        let size = CGSize(width: 100, height: 100)
        let rect = try #require(place(size, size))
        #expect(abs(rect.minX - 21) < 0.0001)
        #expect(abs(rect.minY - 10.5) < 0.0001)
        #expect(abs(rect.width - 58) < 0.0001)
        #expect(abs(rect.height - 58) < 0.0001)
        #expect(place(.zero, size) == nil)
    }
}
