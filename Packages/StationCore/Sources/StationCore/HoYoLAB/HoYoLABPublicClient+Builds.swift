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

private struct WireAvatarInfo: HoYoLABDirectKeyDecodable {
    private enum CodingKeys: String, CodingKey {
        case avatarList = "avatar_list"
    }

    struct Property: Decodable {
        let propertyId: Int
        let base: WireText
        let level: Int?

        private enum CodingKeys: String, CodingKey {
            case propertyId = "property_id", base, level
        }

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

        private enum CodingKeys: String, CodingKey {
            case propertyId = "property_id", final, base
        }

        var preferredValue: String? {
            if let raw = final?.raw, Self.hasNonWhitespace(raw) { return raw }
            if let raw = base?.raw, Self.hasNonWhitespace(raw) { return raw }
            return nil
        }

        private static func hasNonWhitespace(_ text: String) -> Bool {
            for b in text.utf8 {
                if b >= 0x80 { return !text.trimmingCharacters(in: .whitespaces).isEmpty }
                if b != 0x20 && b != 0x09 { return true }
            }
            return false
        }
    }

    struct LossyArray<Element: Decodable>: Decodable {
        let elements: [Element]

        init(from decoder: Decoder) throws {
            if let direct = try? decoder.singleValueContainer().decode([Element].self) {
                elements = direct
                return
            }
            var container = try decoder.unkeyedContainer()
            var result: [Element] = []
            if let count = container.count { result.reserveCapacity(count) }
            while !container.isAtEnd {
                if let value = (try? container.decode(LossyDecodable<Element>.self))?.value {
                    result.append(value)
                }
            }
            elements = result
        }
    }

    struct Suit: Decodable {
        let suitId: Int

        private enum CodingKeys: String, CodingKey {
            case suitId = "suit_id"
        }
    }

    struct Disc: Decodable {
        let level: Int
        let rarity: String?
        let properties: LossyArray<Property>?
        let mainProperties: LossyArray<Property>?
        let equipSuit: Suit?
        let equipmentType: Int

        private enum CodingKeys: String, CodingKey {
            case level, rarity, properties
            case mainProperties = "main_properties"
            case equipSuit = "equip_suit"
            case equipmentType = "equipment_type"
        }

        var disc: DriveDisc? {
            guard let slot = DiscSlot(rawValue: equipmentType), let suitId = equipSuit?.suitId else { return nil }
            var main: StatAmount?
            if let mainProperties {
                for entry in mainProperties.elements {
                    if let amount = entry.amount, slot.allowsMainStat(amount.stat) {
                        main = amount
                        break
                    }
                }
            }
            guard let main else { return nil }
            var subs: [DiscSubstat] = []
            subs.reserveCapacity(4)
            var seenSubMask: UInt32 = 0
            if let properties {
                for entry in properties.elements {
                    guard let sub = entry.substat,
                          sub.amount.stat != main.stat,
                          DiscSlot.isSubstat(sub.amount.stat),
                          (seenSubMask & sub.amount.stat.bitMask) == 0 else { continue }
                    seenSubMask |= sub.amount.stat.bitMask
                    subs.append(sub)
                    if subs.count == 4 { break }
                }
            }
            return DriveDisc(slot: slot, setID: suitId, rarity: rarity.flatMap(Rarity.known), level: level,
                             main: main, subs: subs)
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

        private enum CodingKeys: String, CodingKey {
            case level
            case skillType = "skill_type"
        }
    }

    struct Agent: Decodable {
        let id: Int
        let level: Int
        let rank: Int?
        let equip: LossyArray<Disc>?
        let weapon: LossyDecodable<Weapon>?
        let properties: LossyArray<AgentProperty>?
        let skills: LossyArray<Skill>?

        var build: AgentBuild? {
            var skillLevels: [SkillKind: Int] = [:]
            if let skills {
                skillLevels.reserveCapacity(skills.elements.count)
                for skill in skills.elements {
                    guard skill.level >= 0, let kind = WireAvatarInfo.skillKind(skill.skillType),
                          skillLevels[kind] == nil else { continue }
                    skillLevels[kind] = skill.level
                }
            }
            var stats: StatSheet = [:]
            if let properties {
                stats.reserveCapacity(properties.elements.count)
                for property in properties.elements {
                    guard let stat = WireAvatarInfo.agentStat(property.propertyId),
                          stats[stat] == nil,
                          let raw = property.preferredValue,
                          let value = WireAvatarInfo.number(raw) else { continue }
                    stats[stat] = value
                }
            }
            var slot0: DriveDisc?, slot1: DriveDisc?, slot2: DriveDisc?
            var slot3: DriveDisc?, slot4: DriveDisc?, slot5: DriveDisc?
            var discCount = 0
            if let equip {
                for entry in equip.elements {
                    guard let disc = entry.disc else { continue }
                    switch disc.slot {
                    case .one: if slot0 == nil { slot0 = disc; discCount &+= 1 }
                    case .two: if slot1 == nil { slot1 = disc; discCount &+= 1 }
                    case .three: if slot2 == nil { slot2 = disc; discCount &+= 1 }
                    case .four: if slot3 == nil { slot3 = disc; discCount &+= 1 }
                    case .five: if slot4 == nil { slot4 = disc; discCount &+= 1 }
                    case .six: if slot5 == nil { slot5 = disc; discCount &+= 1 }
                    }
                }
            }
            var discs: [DriveDisc] = []
            discs.reserveCapacity(discCount)
            if let d = slot0 { discs.append(d) }
            if let d = slot1 { discs.append(d) }
            if let d = slot2 { discs.append(d) }
            if let d = slot3 { discs.append(d) }
            if let d = slot4 { discs.append(d) }
            if let d = slot5 { discs.append(d) }
            return AgentBuild(agentID: AgentID(id), source: .hoyolab, level: level, mindscape: rank ?? 0,
                              engine: weapon?.value?.engine, discs: discs, skills: skillLevels, stats: stats)
        }
    }

    // HoYoLAB skill_type codes (genshin.py ZZZSkillType).
    @inline(__always)
    static func skillKind(_ code: Int) -> SkillKind? {
        switch code {
        case 0: .basic
        case 1: .special
        case 2: .dodge
        case 3: .chain
        case 5: .core
        case 6: .assist
        default: nil
        }
    }

    // HoYoLAB agent property ids for out-of-combat totals (genshin.py ZZZPropertyType).
    @inline(__always)
    static func agentStat(_ id: Int) -> StatKind? {
        switch id {
        case 1: .hp
        case 2: .atk
        case 3: .def
        case 4: .impact
        case 5: .critRate
        case 6: .critDMG
        case 7: .anomalyMastery
        case 8: .anomalyProficiency
        case 9: .penRatio
        case 11: .energyRegen
        case 19: .sheerForce
        case 232: .pen
        case 315: .physicalDMG
        case 316: .fireDMG
        case 317: .iceDMG
        case 318: .electricDMG
        case 319: .etherDMG
        case 323: .windDMG
        default: nil
        }
    }

    /// Nil for text that isn't a number, or is one no stat comes near. Saving and showing a build turn these into whole
    /// numbers, which traps on a value too large for one.
    static func number(_ text: String) -> Double? {
        // Fast ASCII path avoiding CharacterSet trimming and Swift Regex evaluation.
        if let inner = text.utf8.withContiguousStorageIfAvailable({ buf -> Double?? in
            guard let ptr = buf.baseAddress else { return .some(nil) }
            var start = 0
            var end = buf.count
            while start < end {
                let b = ptr[start]
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D { start &+= 1 }
                else if b >= 0x80 { return nil } // non-ASCII whitespace: fall back
                else { break }
            }
            while end > start {
                let b = ptr[end &- 1]
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D { end &-= 1 }
                else if b >= 0x80 { return nil }
                else { break }
            }
            if end > start, ptr[end &- 1] == 0x25 { // '%'
                end &-= 1
                while end > start {
                    let b = ptr[end &- 1]
                    if b == 0x20 || b == 0x09 { end &-= 1 }
                    else if b >= 0x80 { return nil }
                    else { break }
                }
            }
            guard start < end else { return .some(nil) }
            var hasComma = false
            var k = start
            while k < end {
                let b = ptr[k]
                if b >= 0x80 { return nil }
                if b == 0x2C { hasComma = true }
                k &+= 1
            }
            if !hasComma {
                guard let value = parseSimpleASCIIDouble(ptr, start, end), abs(value) < 1_000_000_000 else {
                    return .some(nil)
                }
                return .some(value)
            }
            // Validate US thousands (1,234.56) or EU decimal (1.234,56 / 17,5) strictly without regexes.
            let len = end &- start
            guard len < 48 else { return .some(nil) }
            var idx = start
            var negative = false
            if ptr[idx] == 0x2B || ptr[idx] == 0x2D {
                negative = ptr[idx] == 0x2D
                idx &+= 1
            }
            guard idx < end else { return .some(nil) }

            // Check US thousands: [0-9]{1,3}(?:,[0-9]{3})+(?:\.[0-9]+)?
            var usOK = false
            do {
                var p = idx
                var g0 = 0
                while p < end, ptr[p] &- 0x30 <= 9 { g0 &+= 1; p &+= 1 }
                if g0 >= 1 && g0 <= 3 && p < end && ptr[p] == 0x2C {
                    var groups = 0
                    while p < end && ptr[p] == 0x2C {
                        p &+= 1
                        var g = 0
                        while p < end, ptr[p] &- 0x30 <= 9 { g &+= 1; p &+= 1 }
                        if g != 3 { groups = 0; break }
                        groups &+= 1
                    }
                    if groups >= 1 {
                        if p == end {
                            usOK = true
                        } else if ptr[p] == 0x2E {
                            p &+= 1
                            let fStart = p
                            while p < end, ptr[p] &- 0x30 <= 9 { p &+= 1 }
                            if p > fStart && p == end { usOK = true }
                        }
                    }
                }
            }
            if usOK {
                var cleaned: [UInt8] = []
                cleaned.reserveCapacity(len)
                if negative { cleaned.append(0x2D) }
                var p = idx
                while p < end {
                    if ptr[p] != 0x2C { cleaned.append(ptr[p]) }
                    p &+= 1
                }
                let val = cleaned.withUnsafeBufferPointer { cBuf in
                    cBuf.baseAddress.flatMap { parseSimpleASCIIDouble($0, 0, cBuf.count) }
                }
                if let val, abs(val) < 1_000_000_000 { return .some(val) }
                return .some(nil)
            }

            // Check EU decimal: (?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{1,2}
            var euOK = false
            do {
                var p = idx
                var d0 = 0
                while p < end, ptr[p] &- 0x30 <= 9 { d0 &+= 1; p &+= 1 }
                if d0 >= 1 && p < end {
                    var intValid = false
                    if ptr[p] == 0x2C {
                        intValid = true
                    } else if ptr[p] == 0x2E && d0 <= 3 {
                        var groups = 0
                        while p < end && ptr[p] == 0x2E {
                            p &+= 1
                            var g = 0
                            while p < end, ptr[p] &- 0x30 <= 9 { g &+= 1; p &+= 1 }
                            if g != 3 { groups = 0; break }
                            groups &+= 1
                        }
                        if groups >= 1 && p < end && ptr[p] == 0x2C { intValid = true }
                    }
                    if intValid {
                        p &+= 1 // skip ','
                        var frac = 0
                        while p < end, ptr[p] &- 0x30 <= 9 { frac &+= 1; p &+= 1 }
                        if frac >= 1 && frac <= 2 && p == end { euOK = true }
                    }
                }
            }
            if euOK {
                var cleaned: [UInt8] = []
                cleaned.reserveCapacity(len)
                if negative { cleaned.append(0x2D) }
                var p = idx
                while p < end {
                    let b = ptr[p]
                    if b == 0x2C { cleaned.append(0x2E) }
                    else if b != 0x2E { cleaned.append(b) }
                    p &+= 1
                }
                let val = cleaned.withUnsafeBufferPointer { cBuf in
                    cBuf.baseAddress.flatMap { parseSimpleASCIIDouble($0, 0, cBuf.count) }
                }
                if let val, abs(val) < 1_000_000_000 { return .some(val) }
                return .some(nil)
            }
            return .some(nil)
        }), let parsed = inner {
            return parsed
        }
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

    @inline(__always)
    private static func parseSimpleASCIIDouble(_ ptr: UnsafePointer<UInt8>, _ start: Int, _ end: Int) -> Double? {
        var i = start
        var negative = false
        if i < end && (ptr[i] == 0x2D || ptr[i] == 0x2B) {
            negative = ptr[i] == 0x2D
            i &+= 1
        }
        let numStart = i
        var intPart: UInt64 = 0
        var digits = 0
        while i < end {
            let d = ptr[i] &- 0x30
            if d > 9 { break }
            if digits < 15 {
                intPart = intPart &* 10 &+ UInt64(d)
                digits &+= 1
            } else {
                // Fall back to Swift Double parsing for very long strings
                let slice = String(decoding: UnsafeBufferPointer(start: ptr + start, count: end - start), as: UTF8.self)
                return Double(slice)
            }
            i &+= 1
        }
        if i == end {
            guard digits > 0 else { return nil }
            return negative ? -Double(intPart) : Double(intPart)
        }
        if ptr[i] == 0x2E { // '.'
            i &+= 1
            var fracPart: UInt64 = 0
            var fracDigits = 0
            while i < end {
                let d = ptr[i] &- 0x30
                if d > 9 { break }
                if fracDigits < 6 {
                    fracPart = fracPart &* 10 &+ UInt64(d)
                    fracDigits &+= 1
                } else {
                    let slice = String(decoding: UnsafeBufferPointer(start: ptr + start, count: end - start), as: UTF8.self)
                    return Double(slice)
                }
                i &+= 1
            }
            if i == end && (digits > 0 || fracDigits > 0) {
                let scale: Double = switch fracDigits {
                case 0: 1
                case 1: 10
                case 2: 100
                case 3: 1_000
                case 4: 10_000
                case 5: 100_000
                default: 1_000_000
                }
                // Combine the digits before rounding once. Accepted values have at most 9 + 6 digits.
                let val = (Double(intPart) * scale + Double(fracPart)) / scale
                return negative ? -val : val
            }
        }
        guard i > numStart else { return nil }
        let slice = String(decoding: UnsafeBufferPointer(start: ptr + start, count: end - start), as: UTF8.self)
        return Double(slice)
    }

    let avatarList: LossyArray<Agent>

    var agents: [Agent] { avatarList.elements }
}
