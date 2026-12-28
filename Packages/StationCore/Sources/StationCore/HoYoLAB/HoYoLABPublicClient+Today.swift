import Foundation

extension HoYoLABPublicClient {
    public func today(for role: GameRole) async throws(HoYoLABError) -> TodaySnapshot {
        let note = try await transport.read(.note, role: role).payload(WireNote.self)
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
}

private struct WireSeconds: Decodable {
    let value: Int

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
