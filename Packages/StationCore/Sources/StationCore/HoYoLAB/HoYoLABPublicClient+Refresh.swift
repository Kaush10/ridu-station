import Foundation

public enum HoYoLABRead: Hashable, Sendable {
    case today(TodaySnapshot)
    case stats(HoYoLABAccountStats)
    case agents([HoYoLABAgentSummary])
    case bangboos([HoYoLABBangboo])
    case shiyu([ShiyuCycle])
    case assault([AssaultCycle])
}

public struct HoYoLABRefresh: Hashable, Sendable {
    public let gate: HoYoLABReadGate
    public let reads: [HoYoLABRead]

    public var today: TodaySnapshot? {
        reads.lazy.compactMap { read -> TodaySnapshot? in
            if case .today(let snapshot) = read { snapshot } else { nil }
        }.first
    }
}

extension HoYoLABPublicClient {
    public func refresh(_ role: GameRole, gate: HoYoLABReadGate) async -> HoYoLABRefresh {
        guard gate.allowsBackgroundRead(at: now()) else { return HoYoLABRefresh(gate: gate, reads: []) }
        var reads: [HoYoLABRead] = []
        do throws(HoYoLABError) {
            reads.append(.today(try await today(for: role)))
            reads.append(.stats(try await accountStats(for: role)))
            reads.append(.agents(try await agents(for: role)))
            reads.append(.bangboos(try await bangboos(for: role)))
            reads.append(.shiyu([try await shiyuCycle(for: role, schedule: .current),
                                 try await shiyuCycle(for: role, schedule: .previous)].compactMap { $0 }))
            reads.append(.assault([try await assaultCycle(for: role, schedule: .current),
                                   try await assaultCycle(for: role, schedule: .previous)].compactMap { $0 }))
        } catch {
            return HoYoLABRefresh(gate: gate.on(.readFailed(error, at: now())), reads: reads)
        }
        return HoYoLABRefresh(gate: gate.on(.readSucceeded), reads: reads)
    }
}
