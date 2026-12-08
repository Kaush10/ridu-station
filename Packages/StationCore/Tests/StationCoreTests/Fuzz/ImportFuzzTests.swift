import Foundation
import Testing
@testable import StationCore

struct ImportFuzzTests {
    @Test func shuffledPagesAndDuplicatesPreserveEveryUniquePullInOrder() async throws {
        var corpus = SplitMix64(seed: 0x6106)
        var replies: [StubReply] = []
        var cursors = ["0"]
        for page in 0..<96 {
            let low = 10_000 - (page + 1) * 19
            var ids = Array(low..<low + 19)
            for i in ids.indices.reversed() { ids.swapAt(i, corpus.index(i + 1)) }
            ids.append(ids[corpus.index(19)])
            cursors.append(String(try #require(ids.last)))
            let rows = ids.map { id in
                #"{"uid":"1000000042","id":"\#(id)","item_id":"1121","name":"Agent","rank_type":"4","time":"2028-02-29 03:59:59"}"#
            }
            replies.append(.json(#"{"retcode":0,"data":{"list":[\#(rows.joined(separator: ","))]}}"#))
        }
        let pages = Dictionary(zip(cursors, replies), uniquingKeysWith: { first, _ in first })
        let probe = ImportProbe { request in
            guard request.query("real_gacha_type") == "2",
                  let cursor = request.query("end_id"), let page = pages[cursor] else { return SignalFixtures.empty }
            return page
        }
        guard case let .completed(summary) = await probe.run() else {
            Issue.record("Expected a complete paginated import")
            return
        }
        let expected = (10_000 - 96 * 19..<10_000).map(UInt64.init)
        #expect(summary.newRecords.map(\.id.rawValue) == expected)
        #expect(summary.history.records.map(\.id.rawValue) == expected)
        #expect(summary.progress.read == 96 * 20)
        #expect(summary.addedCount == expected.count)
        #expect(summary.progress.newest == HoYoLABFixtures.time("2028-02-29T08:59:59Z"))
        guard case let .completed(replay) = await probe.run(archive: summary.history) else {
            Issue.record("Expected an idempotent import")
            return
        }
        #expect(replay.history == summary.history && replay.addedCount == 0)
    }

    @Test func truncatedSignalPagesYieldTypedImportFailures() async throws {
        var corpus = SplitMix64(seed: 0xBAD10)
        let good = try Fixture.data("Pulls/getGachaLog-exclusive-page2.json")
        for bytes in corpus.truncated(good) {
            let result = await ImportProbe { _ in .json(200, bytes) }.run()
            #expect(result == .failed(.unexpectedResponse(retcode: nil)))
        }
    }
}

extension ImportFuzzTests {
    @Test func mixedAccountRowsCannotEnterOnePullHistory() async throws {
        let fixture = try Fixture.text("Pulls/getGachaLog-exclusive-page2.json")
        let range = try #require(fixture.range(of: "1000000042"))
        let mixed = fixture.replacingCharacters(in: range, with: "1000000099")
        let mixedPage = await ImportProbe { _ in .json(mixed) }.run()
        #expect(mixedPage == .failed(.unexpectedResponse(retcode: 0)))

        let otherAccount = fixture.replacingOccurrences(of: "1000000042", with: "1000000099")
        let changedAfterValidation = await ImportProbe { request in
            .json(request.query("size") == "1" ? fixture : otherAccount)
        }.run()
        #expect(changedAfterValidation == .failed(.unexpectedResponse(retcode: 0)))
    }
}
