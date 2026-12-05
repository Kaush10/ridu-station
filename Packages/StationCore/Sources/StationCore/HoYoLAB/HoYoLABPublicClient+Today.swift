import Foundation

extension HoYoLABPublicClient {
    public func today(for role: GameRole) async throws(HoYoLABError) -> TodaySnapshot {
        let note = try await transport.read(.note, role: role).payload(WireNote.self)
        let readAt = now()
        let after = { (seconds: Int) in readAt.addingTimeInterval(TimeInterval(seconds)) }
        let pass: TodaySnapshot.InterKnotPass = note.memberCard.isOpen && note.memberCard.expTime.value > 0
            ? .active(expiresAt: after(note.memberCard.expTime.value)) : .inactive
        return TodaySnapshot(
            uid: role.uid,
            readAt: readAt,
            battery: BatteryReading(current: note.energy.progress.current, max: note.energy.progress.max,
                                    fullAt: after(note.energy.restore), provenance: .live(readAt: readAt)),
            engagement: .init(current: note.vitality.current, max: note.vitality.max),
            scratchCard: note.cardSign == "CardSignDone" ? .scratched : .available,
            videoStore: WireNote.videoStates[note.vhsSale.saleState],
            interKnotPass: pass,
            riduWeekly: note.weeklyTask.map {
                .init(meter: .init(current: $0.curPoint, max: $0.maxPoint), resetsAt: after($0.refreshTime))
            },
            lostVoidBounty: note.bountyCommission.map {
                .init(meter: .init(current: $0.num, max: $0.total), resetsAt: after($0.refreshTime))
            },
            memberCardClaimedToday: note.memberCard.claimedToday)
    }
}

private struct WireNote: Decodable {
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
    }

    struct WeeklyTask: Decodable {
        let curPoint: Int
        let maxPoint: Int
        let refreshTime: Int
    }

    struct Bounty: Decodable {
        let num: Int
        let total: Int
        let refreshTime: Int
    }

    struct MemberCard: Decodable {
        let isOpen: Bool
        let expTime: WireSeconds
        let memberCardState: String?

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
