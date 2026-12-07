import Foundation
import Testing
@testable import StationCore

struct StoreOpeningBenchmark {
    @Test func reopensTenThousandPulls() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: { StoreFixtures.now })
        let uid = StoreFixtures.uid
        let records = (1...10_000).map { id in
            PullRecord(id: PullID(rawValue: UInt64(id)), channel: .exclusive, itemID: 1081, name: "Item 1081",
                       kind: .agent, rarity: .a, time: StoreFixtures.now.addingTimeInterval(Double(id)))
        }
        try await store.update { archive in
            archive.profiles.upsert(StoreFixtures.role, linkedAccount: nil)
            archive.pulls.merge(records, for: uid)
        }
        let bytes = try #require(folder.bytes("archive.json")).count
        let clock = ContinuousClock()
        var elapsed: [Double] = []
        var cpuTime: [Double] = []
        for run in 0...7 {
            let start = clock.now
            let cpuStart = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            let reopened = try StationPublicStore(folder: folder.url, now: { StoreFixtures.now })
            let cpuMilliseconds = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpuStart) / 1_000_000
            let milliseconds = start.duration(to: clock.now) / .milliseconds(1)
            #expect(reopened.opening == .loaded)
            #expect(await reopened.archive.pulls.history(of: uid).records == records)
            if run > 0 {
                elapsed.append(milliseconds)
                cpuTime.append(cpuMilliseconds)
            }
        }
        print("Store opening (\(bytes) bytes, 10000 pulls), wall ms: \(elapsed), thread CPU ms: \(cpuTime)")
    }
}
