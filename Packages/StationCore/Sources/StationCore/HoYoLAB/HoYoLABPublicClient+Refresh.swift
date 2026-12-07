import Foundation

public enum HoYoLABRead: Hashable, Sendable {
    case today(TodaySnapshot)
    case stats(HoYoLABAccountStats)
    case agents([HoYoLABAgentSummary])
    case bangboos([HoYoLABBangboo])
    case shiyu([ShiyuCycle], complete: Bool = true)
    case assault([AssaultCycle], complete: Bool = true)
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
        } catch .cancelled {
            return HoYoLABRefresh(gate: gate, reads: reads)
        } catch {
            return HoYoLABRefresh(gate: gate.on(.readFailed(error, at: now())), reads: reads)
        }
        let gate = gate.on(.readSucceeded)
        if let halt = await collect(role, into: &reads, wrap: HoYoLABRead.stats, read: accountStats) {
            return halt.finish(gate: gate, reads: reads, at: now())
        }
        if let halt = await collect(role, into: &reads, wrap: HoYoLABRead.agents, read: agents) {
            return halt.finish(gate: gate, reads: reads, at: now())
        }
        if let halt = await collect(role, into: &reads, wrap: HoYoLABRead.bangboos, read: bangboos) {
            return halt.finish(gate: gate, reads: reads, at: now())
        }
        if let halt = await collectCycles(role, into: &reads, wrap: HoYoLABRead.shiyu, read: shiyuCycle) {
            return halt.finish(gate: gate, reads: reads, at: now())
        }
        if let halt = await collectCycles(role, into: &reads, wrap: HoYoLABRead.assault, read: assaultCycle) {
            return halt.finish(gate: gate, reads: reads, at: now())
        }
        return HoYoLABRefresh(gate: gate, reads: reads)
    }

    private enum RefreshHalt {
        case cancelled
        case failed(HoYoLABError)

        func finish(gate: HoYoLABReadGate, reads: [HoYoLABRead], at now: Date) -> HoYoLABRefresh {
            switch self {
            case .cancelled: HoYoLABRefresh(gate: gate, reads: reads)
            case .failed(let error): HoYoLABRefresh(gate: gate.on(.readFailed(error, at: now)), reads: reads)
            }
        }
    }

    private func collect<Value>(
        _ role: GameRole,
        into reads: inout [HoYoLABRead],
        wrap: (Value) -> HoYoLABRead,
        read: (GameRole) async throws(HoYoLABError) -> Value
    ) async -> RefreshHalt? {
        do throws(HoYoLABError) {
            reads.append(wrap(try await read(role)))
            return nil
        } catch .cancelled {
            return .cancelled
        } catch {
            return error.isGlobalFailure ? .failed(error) : nil
        }
    }

    private func collectCycles<Cycle>(
        _ role: GameRole,
        into reads: inout [HoYoLABRead],
        wrap: ([Cycle], Bool) -> HoYoLABRead,
        read: (GameRole, Schedule) async throws(HoYoLABError) -> Cycle?
    ) async -> RefreshHalt? {
        var cycles: [Cycle] = []
        var complete = true
        for schedule in [Schedule.current, .previous] {
            do throws(HoYoLABError) {
                if let cycle = try await read(role, schedule) {
                    cycles.append(cycle)
                }
            } catch .cancelled {
                if !cycles.isEmpty { reads.append(wrap(cycles, false)) }
                return .cancelled
            } catch {
                complete = false
                guard error.isGlobalFailure else { continue }
                if !cycles.isEmpty { reads.append(wrap(cycles, false)) }
                return .failed(error)
            }
        }
        if complete || !cycles.isEmpty {
            reads.append(wrap(cycles, complete))
        }
        return nil
    }
}
