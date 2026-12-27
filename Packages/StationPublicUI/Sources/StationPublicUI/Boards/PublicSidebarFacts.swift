import Foundation
import StationCore

extension PublicRoot {
    public func sidebarFact(_ inputs: PublicInputs) -> StationShellFact? {
        let now = inputs.now
        switch self {
        case .today:
            guard inputs.account.isLinked, let snapshot = inputs.today else { return nil }
            let battery = snapshot.battery.estimated(at: now)
            return StationShellFact(value: "\(battery.current) / \(battery.max)", tone: .quiet)

        case .events:
            let claimable = inputs.activeClaimable
            let toClaim = claimable.filter { !$0.isClaimed }.count
            if toClaim > 0 { return StationShellFact(value: "\(toClaim) to claim", tone: .quiet) }
            return claimable.isEmpty ? nil : StationShellFact(value: "All claimed", tone: .quiet)

        case .endgame:
            guard let next = inputs.openEndgame.first(where: { !$0.isComplete }) else { return nil }
            let left = next.closes.timeIntervalSince(now)
            let name = switch next.mode {
            case .deadlyAssault: "Assault"
            case .shiyuDefense: "Shiyu"
            }
            return left < urgentWindow
                ? StationShellFact(value: "\(name) \(Int((left / 3600).rounded(.up))) h", tone: .urgent)
                : StationShellFact(value: "\(name) \(Int(left) / 86_400) d", tone: .quiet)

        case .agents:
            return inputs.stats.map { StationShellFact(value: "\($0.agentsOwned)", tone: .quiet) }

        case .pulls:
            if let set = inputs.archive.plans.planner(of: inputs.uid).pity[.exclusive] {
                return StationShellFact(value: "Pity \(set.pity.pulls)", tone: .quiet)
            }
            guard let uid = inputs.uid else { return nil }
            let records = inputs.archive.pulls.history(of: uid).records
            var seen = false
            var pity = 0
            for record in records.reversed() where record.channel == .exclusive {
                seen = true
                if record.rarity == .s { break }
                pity &+= 1
            }
            guard seen else { return nil }
            return StationShellFact(value: "Pity \(pity)", tone: .quiet)

        case .codex:
            return nil
        }
    }
}
