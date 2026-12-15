import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct OfficialIconWarmTests {
    @Test(arguments: [0, 1])
    func cancellationStopsMenuRequests(after count: Int) async throws {
        let urls = AgentsStyle.attributes.map { CodexArtwork.icon(for: $0) }
            + AgentsStyle.specialties.map { CodexArtwork.icon(for: $0) }
        let available = urls.compactMap(\.self)
        try #require(available.count > count)

        let requests = await Task { @MainActor in
            var requested: [URL] = []
            if count == 0 { withUnsafeCurrentTask { $0?.cancel() } }
            await OfficialIcon.warm(urls) { url, _ in
                requested.append(url)
                if requested.count == count { withUnsafeCurrentTask { $0?.cancel() } }
            }
            return requested
        }.value

        #expect(requests == Array(available.prefix(count)))
    }

    @Test func warmingKeepsMenuOrderAndPixelSizeAcrossMissingArt() async throws {
        let fire = try #require(CodexArtwork.icon(for: Attribute.fire))
        let stun = try #require(CodexArtwork.icon(for: Specialty.stun))
        var requests: [URL] = []
        await OfficialIcon.warm([fire, nil, stun]) { url, pixels in
            requests.append(url)
            #expect(pixels == 64)
        }
        #expect(requests == [fire, stun])
    }
}
