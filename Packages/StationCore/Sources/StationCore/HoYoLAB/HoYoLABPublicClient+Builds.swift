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
        let envelope = try await transport.readAgentDetail(agents: [agent], role: role)
        if let fast = envelope.fastPayload(parse: { ptr, range in
            WireAvatarInfo.parseFastBuilds(ptr, range: range, wanted: nil, singleID: agent.rawValue)
        }) {
            guard let build = fast.first else { throw .decodeError }
            return build
        }
        let payload = try envelope.payload(WireAvatarInfo.self)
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
        let envelope = try await transport.readAgentDetail(agents: batch, role: role)
        let wanted = Set(batch)
        if let fast = envelope.fastPayload(parse: { ptr, range in
            WireAvatarInfo.parseFastBuilds(ptr, range: range, wanted: wanted, singleID: nil)
        }) {
            return fast
        }
        let payload = try envelope.payload(WireAvatarInfo.self)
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
        if let inner = text.utf8.withContiguousStorageIfAvailable({ buf -> Double?? in
            guard let ptr = buf.baseAddress else { return .some(nil) }
            return numberBytes(ptr, 0, buf.count)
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

    private static func numberBytes(_ ptr: UnsafePointer<UInt8>, _ rawStart: Int, _ rawEnd: Int) -> Double?? {
        var start = rawStart
        var end = rawEnd
        while start < end {
            let b = ptr[start]
            if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D { start &+= 1 }
            else if b >= 0x80 { return nil }
            else { break }
        }
        while end > start {
            let b = ptr[end &- 1]
            if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D { end &-= 1 }
            else if b >= 0x80 { return nil }
            else { break }
        }
        if end > start, ptr[end &- 1] == 0x25 {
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
        let len = end &- start
        guard len < 48 else { return .some(nil) }
        var idx = start
        var negative = false
        if ptr[idx] == 0x2B || ptr[idx] == 0x2D {
            negative = ptr[idx] == 0x2D
            idx &+= 1
        }
        guard idx < end else { return .some(nil) }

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
            return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: len) { cleaned in
                guard let dst = cleaned.baseAddress else { return .some(nil) }
                var outLen = 0
                if negative { dst[0] = 0x2D; outLen = 1 }
                var p = idx
                while p < end {
                    let b = ptr[p]
                    if b != 0x2C { dst[outLen] = b; outLen &+= 1 }
                    p &+= 1
                }
                if let val = parseSimpleASCIIDouble(dst, 0, outLen), abs(val) < 1_000_000_000 { return .some(val) }
                return .some(nil)
            }
        }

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
                    p &+= 1
                    var frac = 0
                    while p < end, ptr[p] &- 0x30 <= 9 { frac &+= 1; p &+= 1 }
                    if frac >= 1 && frac <= 2 && p == end { euOK = true }
                }
            }
        }
        if euOK {
            return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: len) { cleaned in
                guard let dst = cleaned.baseAddress else { return .some(nil) }
                var outLen = 0
                if negative { dst[0] = 0x2D; outLen = 1 }
                var p = idx
                while p < end {
                    let b = ptr[p]
                    if b == 0x2C { dst[outLen] = 0x2E; outLen &+= 1 }
                    else if b != 0x2E { dst[outLen] = b; outLen &+= 1 }
                    p &+= 1
                }
                if let val = parseSimpleASCIIDouble(dst, 0, outLen), abs(val) < 1_000_000_000 { return .some(val) }
                return .some(nil)
            }
        }
        return .some(nil)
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

    static func parseFastBuilds(_ ptr: UnsafePointer<UInt8>, range: Range<Int>,
                                wanted: Set<AgentID>?, singleID: Int?) -> [AgentBuild]? {
        let end = range.upperBound
        var i = range.lowerBound
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] != 0x7D else { return nil }

        var builds: [AgentBuild]?
        while true {
            PlainJSON.skipWS(ptr, end, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)
            if keyLen == 11 && PlainJSON.equalsLiteral(ptr, keyStart, 11, "avatar_list") {
                guard builds == nil, let parsed = parseAvatarList(ptr, end, &i, wanted: wanted, singleID: singleID) else {
                    return nil
                }
                builds = parsed
            } else {
                guard PlainJSON.isCanonicalSnakeKey(ptr, keyStart, keyLen),
                      PlainJSON.skipJSONValue(ptr, end, &i) else { return nil }
            }
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }
        PlainJSON.skipWS(ptr, end, &i)
        guard i == end else { return nil }
        return builds
    }

    private static func parseAvatarList(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int,
                                        wanted: Set<AgentID>?, singleID: Int?) -> [AgentBuild]? {
        guard i < end, ptr[i] == 0x5B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end else { return nil }
        var out: [AgentBuild] = []
        if ptr[i] == 0x5D { i &+= 1; return out }
        out.reserveCapacity(singleID != nil ? 1 : (wanted?.count ?? 10))
        while true {
            PlainJSON.skipWS(ptr, end, &i)
            guard let parsed = parseFastAgent(ptr, end, &i) else { return nil }
            if let singleID {
                if parsed.id == singleID, out.isEmpty, let build = parsed.build {
                    out.append(build)
                }
            } else if let build = parsed.build {
                if wanted == nil || wanted!.contains(build.agentID) {
                    out.append(build)
                }
            }
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x5D { i &+= 1; return out }
            return nil
        }
    }

    private static func parseFastAgent(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int)
        -> (id: Int, build: AgentBuild?)? {
        guard i < end, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] != 0x7D else { return nil }

        var seen: UInt8 = 0
        var id = 0
        var level = 0
        var rank = 0
        var engine: EquippedEngine?
        var skillLevels: [SkillKind: Int] = [:]
        var stats: StatSheet = [:]
        var discs: [DriveDisc] = []

        while true {
            PlainJSON.skipWS(ptr, end, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)

            switch keyLen {
            case 2 where PlainJSON.equalsLiteral(ptr, keyStart, 2, "id"):
                guard (seen & 1) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                id = v; seen |= 1
            case 4 where PlainJSON.equalsLiteral(ptr, keyStart, 4, "rank"):
                guard (seen & 4) == 0 else { return nil }
                if !PlainJSON.consumeNull(ptr, end, &i) {
                    guard let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                    rank = v
                }
                seen |= 4
            case 5:
                if PlainJSON.equalsLiteral(ptr, keyStart, 5, "level") {
                    guard (seen & 2) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                    level = v; seen |= 2
                } else if PlainJSON.equalsLiteral(ptr, keyStart, 5, "equip") {
                    guard (seen & 8) == 0 else { return nil }
                    if !PlainJSON.consumeNull(ptr, end, &i) {
                        guard let parsed = parseFastEquip(ptr, end, &i) else { return nil }
                        discs = parsed
                    }
                    seen |= 8
                } else {
                    guard PlainJSON.isCanonicalSnakeKey(ptr, keyStart, keyLen),
                          PlainJSON.skipJSONValue(ptr, end, &i) else { return nil }
                }
            case 6:
                if PlainJSON.equalsLiteral(ptr, keyStart, 6, "weapon") {
                    guard (seen & 16) == 0 else { return nil }
                    if !PlainJSON.consumeNull(ptr, end, &i) {
                        guard let parsed = parseFastWeapon(ptr, end, &i) else { return nil }
                        engine = parsed.engine
                    }
                    seen |= 16
                } else if PlainJSON.equalsLiteral(ptr, keyStart, 6, "skills") {
                    guard (seen & 32) == 0 else { return nil }
                    if !PlainJSON.consumeNull(ptr, end, &i) {
                        guard parseFastSkills(ptr, end, &i, into: &skillLevels) else { return nil }
                    }
                    seen |= 32
                } else {
                    guard PlainJSON.isCanonicalSnakeKey(ptr, keyStart, keyLen),
                          PlainJSON.skipJSONValue(ptr, end, &i) else { return nil }
                }
            case 10 where PlainJSON.equalsLiteral(ptr, keyStart, 10, "properties"):
                guard (seen & 64) == 0 else { return nil }
                if !PlainJSON.consumeNull(ptr, end, &i) {
                    guard parseFastAgentProperties(ptr, end, &i, into: &stats) else { return nil }
                }
                seen |= 64
            default:
                guard PlainJSON.isCanonicalSnakeKey(ptr, keyStart, keyLen),
                      PlainJSON.skipJSONValue(ptr, end, &i) else { return nil }
            }

            PlainJSON.skipWS(ptr, end, &i)
            guard i < end else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }

        guard (seen & 3) == 3 else { return nil }
        let build = AgentBuild(agentID: AgentID(id), source: .hoyolab, level: level, mindscape: rank,
                               engine: engine, discs: discs, skills: skillLevels, stats: stats)
        return (id, build)
    }

    private static func parseFastRarity(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int) -> Rarity?? {
        if PlainJSON.consumeNull(ptr, end, &i) { return .some(nil) }
        let sStart = i
        guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
        let vStart = sStart &+ 1, vLen = (i &- 1) &- vStart
        guard vLen == 1 else { return .some(nil) }
        switch ptr[vStart] {
        case 0x53: return .some(.s)
        case 0x41: return .some(.a)
        case 0x42: return .some(.b)
        default: return .some(nil)
        }
    }

    private static func parseFastWeapon(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int)
        -> (engine: EquippedEngine?, ok: Bool)? {
        guard i < end, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] != 0x7D else { return nil }
        var seen: UInt8 = 0
        var id = 0, level = 0, star: Int?
        var rarity: Rarity?
        while true {
            PlainJSON.skipWS(ptr, end, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)
            switch keyLen {
            case 2 where PlainJSON.equalsLiteral(ptr, keyStart, 2, "id"):
                guard (seen & 1) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                id = v; seen |= 1
            case 4 where PlainJSON.equalsLiteral(ptr, keyStart, 4, "star"):
                guard (seen & 4) == 0 else { return nil }
                if !PlainJSON.consumeNull(ptr, end, &i) {
                    guard let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                    star = v
                }
                seen |= 4
            case 5 where PlainJSON.equalsLiteral(ptr, keyStart, 5, "level"):
                guard (seen & 2) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                level = v; seen |= 2
            case 6 where PlainJSON.equalsLiteral(ptr, keyStart, 6, "rarity"):
                guard (seen & 8) == 0, let r = parseFastRarity(ptr, end, &i) else { return nil }
                rarity = r; seen |= 8
            default:
                guard PlainJSON.isCanonicalSnakeKey(ptr, keyStart, keyLen),
                      PlainJSON.skipJSONValue(ptr, end, &i) else { return nil }
            }
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }
        guard (seen & 3) == 3 else { return nil }
        let refinement = star ?? 1
        let engine: EquippedEngine?
        if id > 0, (0...60).contains(level), (1...5).contains(refinement) {
            engine = EquippedEngine(id: id, rarity: rarity, level: level,
                                    modification: min(5, max(0, (level - 1) / 10)), refinement: refinement)
        } else {
            engine = nil
        }
        return (engine, true)
    }

    private static func parseFastSkills(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int,
                                        into skillLevels: inout [SkillKind: Int]) -> Bool {
        guard i < end, ptr[i] == 0x5B else { return false }
        i &+= 1
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end else { return false }
        if ptr[i] == 0x5D { i &+= 1; return true }
        skillLevels.reserveCapacity(6)
        while true {
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x7B else { return false }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] != 0x7D else { return false }
            var seen: UInt8 = 0
            var level = 0, skillType = 0
            while true {
                PlainJSON.skipWS(ptr, end, &i)
                let kStart = i
                guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return false }
                let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
                PlainJSON.skipWS(ptr, end, &i)
                guard i < end, ptr[i] == 0x3A else { return false }
                i &+= 1
                PlainJSON.skipWS(ptr, end, &i)
                if keyLen == 5 && PlainJSON.equalsLiteral(ptr, keyStart, 5, "level") {
                    guard (seen & 1) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return false }
                    level = v; seen |= 1
                } else if keyLen == 10 && PlainJSON.equalsLiteral(ptr, keyStart, 10, "skill_type") {
                    guard (seen & 2) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return false }
                    skillType = v; seen |= 2
                } else {
                    guard PlainJSON.isCanonicalSnakeKey(ptr, keyStart, keyLen),
                          PlainJSON.skipJSONValue(ptr, end, &i) else { return false }
                }
                PlainJSON.skipWS(ptr, end, &i)
                guard i < end else { return false }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { i &+= 1; break }
                return false
            }
            guard seen == 3 else { return false }
            if level >= 0, let kind = skillKind(skillType), skillLevels[kind] == nil {
                skillLevels[kind] = level
            }
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end else { return false }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x5D { i &+= 1; return true }
            return false
        }
    }

    @inline(__always)
    private static func readWireTextSpan(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int)
        -> (start: Int, end: Int)? {
        guard i < end else { return nil }
        if ptr[i] == 0x22 {
            let sStart = i
            guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
            return (sStart &+ 1, i &- 1)
        }
        let nStart = i
        if ptr[i] == 0x2D || (ptr[i] >= 0x30 && ptr[i] <= 0x39) {
            guard PlainJSON.skipJSONValue(ptr, end, &i) else { return nil }
            return (nStart, i)
        }
        return nil
    }

    @inline(__always)
    private static func hasNonWhitespaceASCII(_ ptr: UnsafePointer<UInt8>, _ start: Int, _ end: Int) -> Bool {
        var k = start
        while k < end {
            let b = ptr[k]
            if b != 0x20 && b != 0x09 { return true }
            k &+= 1
        }
        return false
    }

    private static func parseFastAgentProperties(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int,
                                                 into stats: inout StatSheet) -> Bool {
        guard i < end, ptr[i] == 0x5B else { return false }
        i &+= 1
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end else { return false }
        if ptr[i] == 0x5D { i &+= 1; return true }
        stats.reserveCapacity(12)
        while true {
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x7B else { return false }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] != 0x7D else { return false }
            var seen: UInt8 = 0
            var propertyID = 0
            var finalSpan: (start: Int, end: Int)?
            var baseSpan: (start: Int, end: Int)?
            while true {
                PlainJSON.skipWS(ptr, end, &i)
                let kStart = i
                guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return false }
                let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
                PlainJSON.skipWS(ptr, end, &i)
                guard i < end, ptr[i] == 0x3A else { return false }
                i &+= 1
                PlainJSON.skipWS(ptr, end, &i)
                if keyLen == 11 && PlainJSON.equalsLiteral(ptr, keyStart, 11, "property_id") {
                    guard (seen & 1) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return false }
                    propertyID = v; seen |= 1
                } else if keyLen == 5 && PlainJSON.equalsLiteral(ptr, keyStart, 5, "final") {
                    guard (seen & 2) == 0 else { return false }
                    if !PlainJSON.consumeNull(ptr, end, &i) {
                        guard let span = readWireTextSpan(ptr, end, &i) else { return false }
                        finalSpan = span
                    }
                    seen |= 2
                } else if keyLen == 4 && PlainJSON.equalsLiteral(ptr, keyStart, 4, "base") {
                    guard (seen & 4) == 0 else { return false }
                    if !PlainJSON.consumeNull(ptr, end, &i) {
                        guard let span = readWireTextSpan(ptr, end, &i) else { return false }
                        baseSpan = span
                    }
                    seen |= 4
                } else {
                    guard PlainJSON.isCanonicalSnakeKey(ptr, keyStart, keyLen),
                          PlainJSON.skipJSONValue(ptr, end, &i) else { return false }
                }
                PlainJSON.skipWS(ptr, end, &i)
                guard i < end else { return false }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { i &+= 1; break }
                return false
            }
            guard (seen & 1) == 1 else { return false }
            if let stat = agentStat(propertyID), stats[stat] == nil {
                let chosen: (start: Int, end: Int)?
                if let f = finalSpan, hasNonWhitespaceASCII(ptr, f.start, f.end) {
                    chosen = f
                } else if let b = baseSpan, hasNonWhitespaceASCII(ptr, b.start, b.end) {
                    chosen = b
                } else {
                    chosen = nil
                }
                if let span = chosen {
                    guard let parsedOpt = numberBytes(ptr, span.start, span.end) else { return false }
                    if let val = parsedOpt { stats[stat] = val }
                }
            }
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end else { return false }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x5D { i &+= 1; return true }
            return false
        }
    }

    private static func parseFastEquip(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int) -> [DriveDisc]? {
        guard i < end, ptr[i] == 0x5B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end else { return nil }
        if ptr[i] == 0x5D { i &+= 1; return [] }
        var slot0: DriveDisc?, slot1: DriveDisc?, slot2: DriveDisc?
        var slot3: DriveDisc?, slot4: DriveDisc?, slot5: DriveDisc?
        var discCount = 0
        while true {
            PlainJSON.skipWS(ptr, end, &i)
            guard let parsed = parseFastDisc(ptr, end, &i) else { return nil }
            if let disc = parsed.disc {
                switch disc.slot {
                case .one: if slot0 == nil { slot0 = disc; discCount &+= 1 }
                case .two: if slot1 == nil { slot1 = disc; discCount &+= 1 }
                case .three: if slot2 == nil { slot2 = disc; discCount &+= 1 }
                case .four: if slot3 == nil { slot3 = disc; discCount &+= 1 }
                case .five: if slot4 == nil { slot4 = disc; discCount &+= 1 }
                case .six: if slot5 == nil { slot5 = disc; discCount &+= 1 }
                }
            }
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x5D { i &+= 1; break }
            return nil
        }
        var discs: [DriveDisc] = []
        discs.reserveCapacity(discCount)
        if let d = slot0 { discs.append(d) }
        if let d = slot1 { discs.append(d) }
        if let d = slot2 { discs.append(d) }
        if let d = slot3 { discs.append(d) }
        if let d = slot4 { discs.append(d) }
        if let d = slot5 { discs.append(d) }
        return discs
    }

    private static func parseFastDisc(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int)
        -> (disc: DriveDisc?, ok: Bool)? {
        guard i < end, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] != 0x7D else { return nil }

        var seen: UInt8 = 0
        var equipmentType = 0
        var level = 0
        var rarity: Rarity?
        var suitID: Int?
        var mainRange: Range<Int>?
        var subsRange: Range<Int>?

        while true {
            PlainJSON.skipWS(ptr, end, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)

            switch keyLen {
            case 5 where PlainJSON.equalsLiteral(ptr, keyStart, 5, "level"):
                guard (seen & 1) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                level = v; seen |= 1
            case 6 where PlainJSON.equalsLiteral(ptr, keyStart, 6, "rarity"):
                guard (seen & 2) == 0, let r = parseFastRarity(ptr, end, &i) else { return nil }
                rarity = r; seen |= 2
            case 10:
                if PlainJSON.equalsLiteral(ptr, keyStart, 10, "equip_suit") {
                    guard (seen & 4) == 0 else { return nil }
                    if !PlainJSON.consumeNull(ptr, end, &i) {
                        guard let sid = parseFastSuit(ptr, end, &i) else { return nil }
                        suitID = sid
                    }
                    seen |= 4
                } else if PlainJSON.equalsLiteral(ptr, keyStart, 10, "properties") {
                    guard (seen & 8) == 0 else { return nil }
                    if !PlainJSON.consumeNull(ptr, end, &i) {
                        let start = i
                        guard PlainJSON.skipJSONValue(ptr, end, &i) else { return nil }
                        subsRange = start..<i
                    }
                    seen |= 8
                } else {
                    guard PlainJSON.isCanonicalSnakeKey(ptr, keyStart, keyLen),
                          PlainJSON.skipJSONValue(ptr, end, &i) else { return nil }
                }
            case 14 where PlainJSON.equalsLiteral(ptr, keyStart, 14, "equipment_type"):
                guard (seen & 16) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                equipmentType = v; seen |= 16
            case 15 where PlainJSON.equalsLiteral(ptr, keyStart, 15, "main_properties"):
                guard (seen & 32) == 0 else { return nil }
                if !PlainJSON.consumeNull(ptr, end, &i) {
                    let start = i
                    guard PlainJSON.skipJSONValue(ptr, end, &i) else { return nil }
                    mainRange = start..<i
                }
                seen |= 32
            default:
                guard PlainJSON.isCanonicalSnakeKey(ptr, keyStart, keyLen),
                      PlainJSON.skipJSONValue(ptr, end, &i) else { return nil }
            }

            PlainJSON.skipWS(ptr, end, &i)
            guard i < end else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }

        guard (seen & 17) == 17 else { return nil }
        guard let slot = DiscSlot(rawValue: equipmentType), let suitID else { return (nil, true) }

        var main: StatAmount?
        if let mRange = mainRange {
            var mi = mRange.lowerBound
            let mEnd = mRange.upperBound
            guard mi < mEnd, ptr[mi] == 0x5B else { return nil }
            mi &+= 1
            PlainJSON.skipWS(ptr, mEnd, &mi)
            guard mi < mEnd else { return nil }
            if ptr[mi] != 0x5D {
                while true {
                    PlainJSON.skipWS(ptr, mEnd, &mi)
                    guard let prop = parseFastDiscProperty(ptr, mEnd, &mi) else { return nil }
                    if main == nil, let amt = prop.amount, slot.allowsMainStat(amt.stat) {
                        main = amt
                    }
                    PlainJSON.skipWS(ptr, mEnd, &mi)
                    guard mi < mEnd else { return nil }
                    if ptr[mi] == 0x2C { mi &+= 1; continue }
                    if ptr[mi] == 0x5D { break }
                    return nil
                }
            }
        }
        guard let main else { return (nil, true) }

        var subs: [DiscSubstat] = []
        if let sRange = subsRange {
            subs.reserveCapacity(4)
            var seenSubMask: UInt32 = 0
            var si = sRange.lowerBound
            let sEnd = sRange.upperBound
            guard si < sEnd, ptr[si] == 0x5B else { return nil }
            si &+= 1
            PlainJSON.skipWS(ptr, sEnd, &si)
            guard si < sEnd else { return nil }
            if ptr[si] != 0x5D {
                while true {
                    PlainJSON.skipWS(ptr, sEnd, &si)
                    guard let prop = parseFastDiscProperty(ptr, sEnd, &si) else { return nil }
                    if subs.count < 4, let amt = prop.amount,
                       amt.stat != main.stat,
                       DiscSlot.isSubstat(amt.stat),
                       (seenSubMask & amt.stat.bitMask) == 0 {
                        seenSubMask |= amt.stat.bitMask
                        let rolls: SubstatRolls = prop.level.flatMap { (1...6).contains($0) ? .exact($0) : nil } ?? .unknown
                        subs.append(DiscSubstat(amt, rolls: rolls))
                    }
                    PlainJSON.skipWS(ptr, sEnd, &si)
                    guard si < sEnd else { return nil }
                    if ptr[si] == 0x2C { si &+= 1; continue }
                    if ptr[si] == 0x5D { break }
                    return nil
                }
            }
        }

        return (DriveDisc(slot: slot, setID: suitID, rarity: rarity, level: level, main: main, subs: subs), true)
    }

    private static func parseFastSuit(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int) -> Int? {
        guard i < end, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] != 0x7D else { return nil }
        var suitID: Int?
        while true {
            PlainJSON.skipWS(ptr, end, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)
            if keyLen == 7 && PlainJSON.equalsLiteral(ptr, keyStart, 7, "suit_id") {
                guard suitID == nil, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                suitID = v
            } else {
                guard PlainJSON.isCanonicalSnakeKey(ptr, keyStart, keyLen),
                      PlainJSON.skipJSONValue(ptr, end, &i) else { return nil }
            }
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }
        return suitID
    }

    private static func parseFastDiscProperty(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int)
        -> (amount: StatAmount?, level: Int?)? {
        guard i < end, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] != 0x7D else { return nil }
        var seen: UInt8 = 0
        var propertyID = 0
        var baseSpan: (start: Int, end: Int)?
        var level: Int?
        while true {
            PlainJSON.skipWS(ptr, end, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)
            if keyLen == 11 && PlainJSON.equalsLiteral(ptr, keyStart, 11, "property_id") {
                guard (seen & 1) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                propertyID = v; seen |= 1
            } else if keyLen == 4 && PlainJSON.equalsLiteral(ptr, keyStart, 4, "base") {
                guard (seen & 2) == 0, let span = readWireTextSpan(ptr, end, &i) else { return nil }
                baseSpan = span; seen |= 2
            } else if keyLen == 5 && PlainJSON.equalsLiteral(ptr, keyStart, 5, "level") {
                guard (seen & 4) == 0 else { return nil }
                if !PlainJSON.consumeNull(ptr, end, &i) {
                    guard let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                    level = v
                }
                seen |= 4
            } else {
                guard PlainJSON.isCanonicalSnakeKey(ptr, keyStart, keyLen),
                      PlainJSON.skipJSONValue(ptr, end, &i) else { return nil }
            }
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }
        guard (seen & 3) == 3, let baseSpan else { return nil }
        guard let stat = StatKind(propertyID: propertyID) else { return (nil, level) }
        guard let parsedOpt = numberBytes(ptr, baseSpan.start, baseSpan.end) else { return nil }
        guard let value = parsedOpt else { return (nil, level) }
        return (StatAmount(stat, value), level)
    }
}
