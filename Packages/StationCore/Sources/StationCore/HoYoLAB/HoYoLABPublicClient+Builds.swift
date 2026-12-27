import Foundation

public struct HoYoLABAgentBuildsRead: Hashable, Sendable {
    public let builds: [AgentBuild]
    public let error: HoYoLABError?

    public init(builds: [AgentBuild], error: HoYoLABError? = nil) {
        self.builds = builds
        self.error = error
    }

    public var isComplete: Bool { error == nil }
}

extension HoYoLABPublicClient {
    public func agentBuild(_ agent: AgentID, for role: GameRole) async throws(HoYoLABError) -> AgentBuild {
        let query = [URLQueryItem(name: "id_list[]", value: String(agent.rawValue))]
        let payload = try await transport.read(.agentDetail, role: role, extra: query).payload(WireAvatarInfo.self)
        guard let build = payload.agents.lazy.filter({ $0.id == agent.rawValue }).compactMap(\.build).first else {
            throw .decodeError
        }
        return build
    }

    /// Reads builds `batchSize` agents per request, falling back to smaller chunks and single-agent requests when a
    /// batch fails. Agents HoYoLAB omits or sends in a shape this version can't read are left out.
    public func agentBuilds(_ agents: [AgentID], for role: GameRole) async throws(HoYoLABError) -> [AgentBuild] {
        let result = await readAgentBuilds(agents, for: role)
        if result.error == .cancelled { throw .cancelled }
        if result.builds.isEmpty, let error = result.error { throw error }
        return result.builds
    }

    /// Reads builds for `agents` with batch fallback and polite pacing, keeping every build that succeeds even when a
    /// later batch or individual agent fails.
    public func readAgentBuilds(
        _ agents: [AgentID],
        for role: GameRole,
        onBatch: (@Sendable ([AgentBuild]) async -> Void)? = nil
    ) async -> HoYoLABAgentBuildsRead {
        guard !agents.isEmpty else { return HoYoLABAgentBuildsRead(builds: [], error: nil) }
        var state = BuildReadState(batchSize: Self.batchSize)
        var index = 0
        while index < agents.count {
            if Task.isCancelled {
                return HoYoLABAgentBuildsRead(builds: state.builds, error: .cancelled)
            }
            let end = min(index + Self.batchSize, agents.count)
            let group = Array(agents[index..<end])
            index = end
            let before = state.builds.count
            let halted = await readGroup(group, for: role, state: &state)
            if state.builds.count > before, let onBatch {
                await onBatch(Array(state.builds[before...]))
            }
            if halted { break }
        }
        if Task.isCancelled {
            state.recordError(.cancelled)
        } else if !agents.allSatisfy(state.seen.contains) {
            state.recordError(.decodeError)
        }
        return HoYoLABAgentBuildsRead(builds: state.builds, error: state.error)
    }

    static let batchSize = 10
    static let maxConsecutiveSingleFailures = 3

    private struct BuildReadState {
        var builds: [AgentBuild] = []
        var seen: Set<AgentID> = []
        var error: HoYoLABError?
        var effectiveBatchSize: Int
        var batchFailureObserved = false
        var singleSuccessesAfterBatchFailure = 0
        var consecutiveSingleFailures = 0
        var hasSentRequest = false

        init(batchSize: Int) {
            effectiveBatchSize = max(1, batchSize)
        }

        mutating func append(_ decoded: [AgentBuild]) {
            for build in decoded where seen.insert(build.agentID).inserted {
                builds.append(build)
            }
        }

        mutating func recordError(_ incoming: HoYoLABError) {
            if error == nil || incoming == .cancelled || incoming.isGlobalFailure {
                error = incoming
            }
        }
    }

    private func readGroup(_ group: [AgentID], for role: GameRole, state: inout BuildReadState) async -> Bool {
        var queue = Self.chunked(group, size: state.effectiveBatchSize)
        while !queue.isEmpty {
            let chunk = queue.removeFirst()
            if chunk.count > state.effectiveBatchSize {
                queue.insert(contentsOf: Self.chunked(chunk, size: state.effectiveBatchSize), at: 0)
                continue
            }
            if state.hasSentRequest, buildRequestPause > .zero {
                do {
                    try await Task.sleep(for: buildRequestPause)
                } catch {
                    state.recordError(.cancelled)
                    return true
                }
            }
            if Task.isCancelled {
                state.recordError(.cancelled)
                return true
            }
            state.hasSentRequest = true
            do throws(HoYoLABError) {
                let decoded = try await fetchBatch(chunk, for: role)
                state.append(decoded)
                state.consecutiveSingleFailures = 0
                if chunk.count == 1, state.batchFailureObserved {
                    state.singleSuccessesAfterBatchFailure += 1
                    if state.singleSuccessesAfterBatchFailure >= 2 {
                        state.effectiveBatchSize = 1
                    }
                } else if chunk.count > 1 {
                    state.batchFailureObserved = false
                    state.singleSuccessesAfterBatchFailure = 0
                }
            } catch .cancelled {
                state.recordError(.cancelled)
                return true
            } catch {
                if error.isGlobalFailure {
                    state.recordError(error)
                    return true
                }
                if chunk.count > 1 {
                    state.batchFailureObserved = true
                    state.singleSuccessesAfterBatchFailure = 0
                    let mid = chunk.count / 2
                    queue.insert(contentsOf: [Array(chunk[..<mid]), Array(chunk[mid...])], at: 0)
                } else {
                    state.recordError(error)
                    state.singleSuccessesAfterBatchFailure = 0
                    state.consecutiveSingleFailures += 1
                    if state.consecutiveSingleFailures >= Self.maxConsecutiveSingleFailures {
                        return true
                    }
                }
            }
        }
        return false
    }

    private func fetchBatch(_ batch: [AgentID], for role: GameRole) async throws(HoYoLABError) -> [AgentBuild] {
        let query = batch.map { URLQueryItem(name: "id_list[]", value: String($0.rawValue)) }
        let payload = try await transport.read(.agentDetail, role: role, extra: query).payload(WireAvatarInfo.self)
        let wanted = Set(batch)
        return payload.agents.compactMap(\.build).filter { wanted.contains($0.agentID) }
    }

    private static func chunked(_ ids: [AgentID], size: Int) -> [[AgentID]] {
        let step = max(1, size)
        return stride(from: 0, to: ids.count, by: step).map { start in
            Array(ids[start..<min(start + step, ids.count)])
        }
    }
}

private struct LossyDecodable<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? decoder.singleValueContainer().decode(Value.self)
    }
}

private struct WireText: Decodable {
    let raw: String

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            raw = string
        } else if let int = try? container.decode(Int.self) {
            raw = String(int)
        } else if let double = try? container.decode(Double.self) {
            raw = String(double)
        } else {
            throw DecodingError.typeMismatch(
                String.self,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Expected text or number")
            )
        }
    }
}

private struct WireAvatarInfo: Decodable {
    struct Property: Decodable {
        let propertyId: Int
        let base: WireText
        let level: Int?

        var amount: StatAmount? {
            guard let stat = StatKind(propertyID: propertyId), let value = WireAvatarInfo.number(base.raw) else { return nil }
            return StatAmount(stat, value)
        }

        var substat: DiscSubstat? {
            amount.map { DiscSubstat($0, rolls: level.flatMap { (1...6).contains($0) ? .exact($0) : nil } ?? .unknown) }
        }
    }

    struct AgentProperty: Decodable {
        let propertyId: Int
        let final: WireText?
        let base: WireText?

        var preferredValue: String? {
            if let final = final?.raw.trimmingCharacters(in: .whitespaces), !final.isEmpty { return final }
            if let base = base?.raw.trimmingCharacters(in: .whitespaces), !base.isEmpty { return base }
            return nil
        }
    }

    struct Suit: Decodable {
        let suitId: Int
    }

    struct Disc: Decodable {
        let level: Int
        let rarity: String?
        let properties: [LossyDecodable<Property>]?
        let mainProperties: [LossyDecodable<Property>]?
        let equipSuit: Suit?
        let equipmentType: Int

        var disc: DriveDisc? {
            guard let slot = DiscSlot(rawValue: equipmentType),
                  let main = (mainProperties ?? []).lazy.compactMap(\.value?.amount).first(where: {
                      slot.allowedMainStats.contains($0.stat)
                  }),
                  let suitId = equipSuit?.suitId else { return nil }
            var seenStats: Set<StatKind> = [main.stat]
            let subs = (properties ?? []).compactMap(\.value).compactMap(\.substat).filter { sub in
                DiscSlot.substatPool.contains(sub.amount.stat) && seenStats.insert(sub.amount.stat).inserted
            }
            return DriveDisc(slot: slot, setID: suitId, rarity: rarity.flatMap(Rarity.known), level: level,
                             main: main, subs: Array(subs.prefix(4)))
        }
    }

    struct Weapon: Decodable {
        let id: Int
        let level: Int
        let star: Int?
        let rarity: String?

        // W-Engines ascend at levels 10, 20, 30, 40 and 50; HoYoLAB omits the stage, so a level on a
        // breakpoint counts as not yet ascended.
        var engine: EquippedEngine? {
            let refinement = star ?? 1
            guard id > 0, (0...60).contains(level), (1...5).contains(refinement) else { return nil }
            return EquippedEngine(id: id, rarity: rarity.flatMap(Rarity.known), level: level,
                                  modification: min(5, max(0, (level - 1) / 10)), refinement: refinement)
        }
    }

    struct Skill: Decodable {
        let level: Int
        let skillType: Int
    }

    struct Agent: Decodable {
        let id: Int
        let level: Int
        let rank: Int?
        let equip: [LossyDecodable<Disc>]?
        let weapon: LossyDecodable<Weapon>?
        let properties: [LossyDecodable<AgentProperty>]?
        let skills: [LossyDecodable<Skill>]?

        var build: AgentBuild? {
            let levels: [(SkillKind, Int)] = (skills ?? []).compactMap(\.value).compactMap { skill in
                WireAvatarInfo.skillKinds[skill.skillType].map { ($0, skill.level) }
            }
            let skillLevels = [SkillKind: Int](levels, uniquingKeysWith: { first, _ in first })
            let totals: [(StatKind, Double)] = (properties ?? []).compactMap(\.value).compactMap { property in
                guard let stat = WireAvatarInfo.agentStats[property.propertyId],
                      let raw = property.preferredValue,
                      let value = WireAvatarInfo.number(raw) else { return nil }
                return (stat, value)
            }
            let stats = StatSheet(totals, uniquingKeysWith: { first, _ in first })
            var discsBySlot: [DiscSlot: DriveDisc] = [:]
            for disc in (equip ?? []).compactMap(\.value).compactMap(\.disc) where discsBySlot[disc.slot] == nil {
                discsBySlot[disc.slot] = disc
            }
            let discs = DiscSlot.allCases.compactMap { discsBySlot[$0] }
            return AgentBuild(agentID: AgentID(id), source: .hoyolab, level: level, mindscape: rank ?? 0,
                              engine: weapon?.value?.engine, discs: discs, skills: skillLevels, stats: stats)
        }
    }

    // HoYoLAB skill_type codes (genshin.py ZZZSkillType).
    static let skillKinds: [Int: SkillKind] = [0: .basic, 1: .special, 2: .dodge, 3: .chain, 5: .core, 6: .assist]

    // HoYoLAB agent property ids for out-of-combat totals (genshin.py ZZZPropertyType).
    static let agentStats: [Int: StatKind] = [
        1: .hp, 2: .atk, 3: .def, 4: .impact, 5: .critRate, 6: .critDMG, 7: .anomalyMastery, 8: .anomalyProficiency,
        9: .penRatio, 11: .energyRegen, 19: .sheerForce, 232: .pen,
        315: .physicalDMG, 316: .fireDMG, 317: .iceDMG, 318: .electricDMG, 319: .etherDMG, 323: .windDMG,
    ]

    /// Nil for text that isn't a number, or is one no stat comes near. Saving and showing a build turn these into whole
    /// numbers, which traps on a value too large for one.
    static func number(_ text: String) -> Double? {
        var raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.last == "%" { raw = raw.dropLast().trimmingCharacters(in: .whitespaces) }
        if raw.contains(",") {
            if raw.wholeMatch(of: /[+-]?[0-9]{1,3}(?:,[0-9]{3})+(?:\.[0-9]+)?/) != nil {
                raw.removeAll { $0 == "," }
            } else if raw.wholeMatch(of: /[+-]?(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{1,2}/) != nil {
                raw.removeAll { $0 == "." }
                raw = raw.replacingOccurrences(of: ",", with: ".")
            } else {
                return nil
            }
        }
        guard let value = Double(raw), abs(value) < 1_000_000_000 else { return nil }
        return value
    }

    let avatarList: [LossyDecodable<Agent>]

    var agents: [Agent] { avatarList.compactMap(\.value) }
}
