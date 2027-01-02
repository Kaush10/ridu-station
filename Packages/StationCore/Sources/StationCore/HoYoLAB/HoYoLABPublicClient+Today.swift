import Foundation

extension HoYoLABPublicClient {
    public func today(for role: GameRole) async throws(HoYoLABError) -> TodaySnapshot {
        let envelope = try await transport.read(.note, role: role)
        let note: WireNote
        if let fast = envelope.fastPayload(parse: WireNote.parseFast) {
            note = fast
        } else {
            note = try envelope.payload(WireNote.self)
        }
        guard note.energy.progress.current >= 0, note.energy.progress.max > 0 else { throw .decodeError }
        let readAt = now()
        func after(_ seconds: Int) throws(HoYoLABError) -> Date {
            let instant = readAt.addingTimeInterval(TimeInterval(seconds))
            guard GameClock.supportedInstants.contains(instant) else { throw .decodeError }
            return instant
        }
        func meter(current: Int, max: Int) throws(HoYoLABError) -> TodaySnapshot.Meter {
            guard current >= 0, max >= 0 else { throw .decodeError }
            return .init(current: current, max: max)
        }
        let pass: TodaySnapshot.InterKnotPass = note.memberCard.isOpen && note.memberCard.expTime.value > 0
            ? .active(expiresAt: try after(note.memberCard.expTime.value)) : .inactive
        return TodaySnapshot(
            uid: role.uid,
            readAt: readAt,
            battery: BatteryReading(current: note.energy.progress.current, max: note.energy.progress.max,
                                    fullAt: try after(note.energy.restore), provenance: .live(readAt: readAt)),
            engagement: try meter(current: note.vitality.current, max: note.vitality.max),
            scratchCard: note.cardSign == "CardSignDone" ? .scratched : .available,
            videoStore: WireNote.videoStates[note.vhsSale.saleState],
            interKnotPass: pass,
            riduWeekly: try note.weeklyTask.map { task throws(HoYoLABError) in
                .init(meter: try meter(current: task.curPoint, max: task.maxPoint), resetsAt: try after(task.refreshTime))
            },
            lostVoidBounty: try note.bountyCommission.map { bounty throws(HoYoLABError) in
                .init(meter: try meter(current: bounty.num, max: bounty.total), resetsAt: try after(bounty.refreshTime))
            },
            memberCardClaimedToday: note.memberCard.claimedToday)
    }
}

private struct WireNote: HoYoLABDirectKeyDecodable {
    static let videoStates: [String: TodaySnapshot.VideoStore] = [
        "SaleStateNo": .closed, "SaleStateDoing": .running, "SaleStateDone": .revenueReady,
    ]

    struct Energy: Decodable {
        struct Progress: Decodable {
            let current: Int
            let max: Int
        }

        let progress: Progress
        let restore: Int
    }

    struct Meter: Decodable {
        let current: Int
        let max: Int
    }

    struct Sale: Decodable {
        let saleState: String

        private enum CodingKeys: String, CodingKey {
            case saleState = "sale_state"
        }
    }

    struct WeeklyTask: Decodable {
        let curPoint: Int
        let maxPoint: Int
        let refreshTime: Int

        private enum CodingKeys: String, CodingKey {
            case curPoint = "cur_point", maxPoint = "max_point", refreshTime = "refresh_time"
        }
    }

    struct Bounty: Decodable {
        let num: Int
        let total: Int
        let refreshTime: Int

        private enum CodingKeys: String, CodingKey {
            case num, total, refreshTime = "refresh_time"
        }
    }

    struct MemberCard: Decodable {
        let isOpen: Bool
        let expTime: WireSeconds
        let memberCardState: String?

        private enum CodingKeys: String, CodingKey {
            case isOpen = "is_open", expTime = "exp_time", memberCardState = "member_card_state"
        }

        var claimedToday: Bool? {
            switch memberCardState {
            case "MemberCardStateACK": true
            case "MemberCardStateNo": false
            default: nil
            }
        }
    }

    let energy: Energy
    let vitality: Meter
    let vhsSale: Sale
    let cardSign: String
    let weeklyTask: WeeklyTask?
    let bountyCommission: Bounty?
    let memberCard: MemberCard

    private enum CodingKeys: String, CodingKey {
        case energy, vitality
        case vhsSale = "vhs_sale"
        case cardSign = "card_sign"
        case weeklyTask = "weekly_task"
        case bountyCommission = "bounty_commission"
        case memberCard = "member_card"
    }

    static func parseFast(_ ptr: UnsafePointer<UInt8>, _ range: Range<Int>) -> WireNote? {
        let end = range.upperBound
        var i = range.lowerBound
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] != 0x7D else { return nil }

        var seen: UInt8 = 0
        var energy: Energy?
        var vitality: Meter?
        var vhsSale: Sale?
        var cardSign: String?
        var weeklyTask: WeeklyTask?
        var bountyCommission: Bounty?
        var memberCard: MemberCard?

        while true {
            PlainJSON.skipWS(ptr, end, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1
            let keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)

            switch keyLen {
            case 6 where PlainJSON.equalsLiteral(ptr, keyStart, 6, "energy"):
                guard (seen & 1) == 0, let parsed = parseEnergy(ptr, end, &i) else { return nil }
                energy = parsed; seen |= 1
            case 8:
                if PlainJSON.equalsLiteral(ptr, keyStart, 8, "vitality") {
                    guard (seen & 2) == 0, let parsed = parseMeter(ptr, end, &i) else { return nil }
                    vitality = parsed; seen |= 2
                } else if PlainJSON.equalsLiteral(ptr, keyStart, 8, "vhs_sale") {
                    guard (seen & 4) == 0, let parsed = parseSale(ptr, end, &i) else { return nil }
                    vhsSale = parsed; seen |= 4
                } else {
                    guard PlainJSON.isCanonicalSnakeKey(ptr, keyStart, keyLen),
                          PlainJSON.skipJSONValue(ptr, end, &i) else { return nil }
                }
            case 9 where PlainJSON.equalsLiteral(ptr, keyStart, 9, "card_sign"):
                guard (seen & 8) == 0, let parsed = parseCardSign(ptr, end, &i) else { return nil }
                cardSign = parsed; seen |= 8
            case 11:
                if PlainJSON.equalsLiteral(ptr, keyStart, 11, "weekly_task") {
                    guard (seen & 16) == 0 else { return nil }
                    if !PlainJSON.consumeNull(ptr, end, &i) {
                        guard let parsed = parseWeeklyTask(ptr, end, &i) else { return nil }
                        weeklyTask = parsed
                    }
                    seen |= 16
                } else if PlainJSON.equalsLiteral(ptr, keyStart, 11, "member_card") {
                    guard (seen & 32) == 0, let parsed = parseMemberCard(ptr, end, &i) else { return nil }
                    memberCard = parsed; seen |= 32
                } else {
                    guard PlainJSON.isCanonicalSnakeKey(ptr, keyStart, keyLen),
                          PlainJSON.skipJSONValue(ptr, end, &i) else { return nil }
                }
            case 17 where PlainJSON.equalsLiteral(ptr, keyStart, 17, "bounty_commission"):
                guard (seen & 64) == 0 else { return nil }
                if !PlainJSON.consumeNull(ptr, end, &i) {
                    guard let parsed = parseBounty(ptr, end, &i) else { return nil }
                    bountyCommission = parsed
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
        PlainJSON.skipWS(ptr, end, &i)
        guard i == end, let energy, let vitality, let vhsSale, let cardSign, let memberCard else { return nil }
        return WireNote(energy: energy, vitality: vitality, vhsSale: vhsSale, cardSign: cardSign,
                        weeklyTask: weeklyTask, bountyCommission: bountyCommission, memberCard: memberCard)
    }

    private static func parseMeter(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int) -> Meter? {
        guard i < end, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var seen: UInt8 = 0
        var current = 0, max = 0
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] != 0x7D else { return nil }
        while true {
            PlainJSON.skipWS(ptr, end, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)
            if keyLen == 7 && PlainJSON.equalsLiteral(ptr, keyStart, 7, "current") {
                guard (seen & 1) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                current = v; seen |= 1
            } else if keyLen == 3 && PlainJSON.equalsLiteral(ptr, keyStart, 3, "max") {
                guard (seen & 2) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                max = v; seen |= 2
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
        guard seen == 3 else { return nil }
        return Meter(current: current, max: max)
    }

    private static func parseEnergy(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int) -> Energy? {
        guard i < end, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var seen: UInt8 = 0
        var progress: Energy.Progress?
        var restore = 0
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] != 0x7D else { return nil }
        while true {
            PlainJSON.skipWS(ptr, end, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)
            if keyLen == 8 && PlainJSON.equalsLiteral(ptr, keyStart, 8, "progress") {
                guard (seen & 1) == 0, let m = parseMeter(ptr, end, &i) else { return nil }
                progress = Energy.Progress(current: m.current, max: m.max); seen |= 1
            } else if keyLen == 7 && PlainJSON.equalsLiteral(ptr, keyStart, 7, "restore") {
                guard (seen & 2) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                restore = v; seen |= 2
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
        guard seen == 3, let progress else { return nil }
        return Energy(progress: progress, restore: restore)
    }

    private static func parseSale(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int) -> Sale? {
        guard i < end, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var saleState: String?
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] != 0x7D else { return nil }
        while true {
            PlainJSON.skipWS(ptr, end, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)
            if keyLen == 10 && PlainJSON.equalsLiteral(ptr, keyStart, 10, "sale_state") {
                guard saleState == nil else { return nil }
                let sStart = i
                guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
                let vStart = sStart &+ 1, vLen = (i &- 1) &- vStart
                if vLen == 14 && PlainJSON.equalsLiteral(ptr, vStart, 14, "SaleStateDoing") {
                    saleState = "SaleStateDoing"
                } else if vLen == 13 && PlainJSON.equalsLiteral(ptr, vStart, 13, "SaleStateDone") {
                    saleState = "SaleStateDone"
                } else if vLen == 11 && PlainJSON.equalsLiteral(ptr, vStart, 11, "SaleStateNo") {
                    saleState = "SaleStateNo"
                } else {
                    saleState = String(decoding: UnsafeBufferPointer(start: ptr + vStart, count: vLen), as: UTF8.self)
                }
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
        guard let saleState else { return nil }
        return Sale(saleState: saleState)
    }

    private static func parseCardSign(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int) -> String? {
        let sStart = i
        guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
        let vStart = sStart &+ 1, vLen = (i &- 1) &- vStart
        if vLen == 12 && PlainJSON.equalsLiteral(ptr, vStart, 12, "CardSignDone") { return "CardSignDone" }
        if vLen == 10 && PlainJSON.equalsLiteral(ptr, vStart, 10, "CardSignNo") { return "CardSignNo" }
        return String(decoding: UnsafeBufferPointer(start: ptr + vStart, count: vLen), as: UTF8.self)
    }

    private static func parseWeeklyTask(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int) -> WeeklyTask? {
        guard i < end, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var seen: UInt8 = 0
        var curPoint = 0, maxPoint = 0, refreshTime = 0
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] != 0x7D else { return nil }
        while true {
            PlainJSON.skipWS(ptr, end, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)
            if keyLen == 9 && PlainJSON.equalsLiteral(ptr, keyStart, 9, "cur_point") {
                guard (seen & 1) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                curPoint = v; seen |= 1
            } else if keyLen == 9 && PlainJSON.equalsLiteral(ptr, keyStart, 9, "max_point") {
                guard (seen & 2) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                maxPoint = v; seen |= 2
            } else if keyLen == 12 && PlainJSON.equalsLiteral(ptr, keyStart, 12, "refresh_time") {
                guard (seen & 4) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                refreshTime = v; seen |= 4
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
        guard seen == 7 else { return nil }
        return WeeklyTask(curPoint: curPoint, maxPoint: maxPoint, refreshTime: refreshTime)
    }

    private static func parseBounty(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int) -> Bounty? {
        guard i < end, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var seen: UInt8 = 0
        var num = 0, total = 0, refreshTime = 0
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] != 0x7D else { return nil }
        while true {
            PlainJSON.skipWS(ptr, end, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)
            if keyLen == 3 && PlainJSON.equalsLiteral(ptr, keyStart, 3, "num") {
                guard (seen & 1) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                num = v; seen |= 1
            } else if keyLen == 5 && PlainJSON.equalsLiteral(ptr, keyStart, 5, "total") {
                guard (seen & 2) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                total = v; seen |= 2
            } else if keyLen == 12 && PlainJSON.equalsLiteral(ptr, keyStart, 12, "refresh_time") {
                guard (seen & 4) == 0, let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                refreshTime = v; seen |= 4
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
        guard seen == 7 else { return nil }
        return Bounty(num: num, total: total, refreshTime: refreshTime)
    }

    private static func parseMemberCard(_ ptr: UnsafePointer<UInt8>, _ end: Int, _ i: inout Int) -> MemberCard? {
        guard i < end, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var seen: UInt8 = 0
        var isOpen = false
        var expTime = 0
        var state: String?
        PlainJSON.skipWS(ptr, end, &i)
        guard i < end, ptr[i] != 0x7D else { return nil }
        while true {
            PlainJSON.skipWS(ptr, end, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, end, &i)
            guard i < end, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, end, &i)
            if keyLen == 7 && PlainJSON.equalsLiteral(ptr, keyStart, 7, "is_open") {
                guard (seen & 1) == 0, let v = PlainJSON.parseBool(ptr, end, &i) else { return nil }
                isOpen = v; seen |= 1
            } else if keyLen == 8 && PlainJSON.equalsLiteral(ptr, keyStart, 8, "exp_time") {
                guard (seen & 2) == 0 else { return nil }
                if i < end, ptr[i] == 0x22 {
                    i &+= 1
                    guard let v = PlainJSON.parseSignedInt(ptr, end, &i), i < end, ptr[i] == 0x22 else { return nil }
                    i &+= 1
                    expTime = v
                } else {
                    guard let v = PlainJSON.parseSignedInt(ptr, end, &i) else { return nil }
                    expTime = v
                }
                seen |= 2
            } else if keyLen == 17 && PlainJSON.equalsLiteral(ptr, keyStart, 17, "member_card_state") {
                guard (seen & 4) == 0 else { return nil }
                if !PlainJSON.consumeNull(ptr, end, &i) {
                    let sStart = i
                    guard PlainJSON.skipPlainString(ptr, end, &i, asciiOnly: true) else { return nil }
                    let vStart = sStart &+ 1, vLen = (i &- 1) &- vStart
                    if vLen == 18 && PlainJSON.equalsLiteral(ptr, vStart, 18, "MemberCardStateACK") {
                        state = "MemberCardStateACK"
                    } else if vLen == 17 && PlainJSON.equalsLiteral(ptr, vStart, 17, "MemberCardStateNo") {
                        state = "MemberCardStateNo"
                    } else {
                        state = String(decoding: UnsafeBufferPointer(start: ptr + vStart, count: vLen), as: UTF8.self)
                    }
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
        guard (seen & 3) == 3 else { return nil }
        return MemberCard(isOpen: isOpen, expTime: WireSeconds(value: expTime), memberCardState: state)
    }
}

private struct WireSeconds: Decodable {
    let value: Int

    init(value: Int) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Int.self) {
            value = number
        } else if let number = Int(try container.decode(String.self)) {
            value = number
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a count of seconds")
        }
    }
}
