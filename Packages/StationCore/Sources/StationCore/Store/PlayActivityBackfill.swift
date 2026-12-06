import Foundation

public struct PlayActivityBackfill: Hashable, Codable, Sendable {
    static let version = 3

    enum Day: String, Hashable, Codable, Sendable {
        case partial, full

        var state: PlayActivityMatrix.DayState { self == .full ? .dailiesComplete : .active }
    }

    let days: [GameDay: Day]
    let completedVersion: Int?

    func merging(_ other: PlayActivityBackfill) -> PlayActivityBackfill {
        let days = days.merging(other.days) { local, incoming in local == .full ? .full : incoming }
        let version = [completedVersion, other.completedVersion].compactMap { $0 }.max()
        return PlayActivityBackfill(days: days, completedVersion: version)
    }
}
