public enum PullGoalSummary {
    public static func compact(_ goals: [PullGoal], nameResolver: (AgentID) -> String) -> String {
        var summary = ""
        var previous = goals.startIndex
        var start = goals.startIndex
        while start < goals.endIndex {
            var end = start + 1
            switch goals[start].kind {
            case .named(let first):
                var last = first
                while end < goals.endIndex, let next = goals[end].namedTarget,
                      next.agent == first.agent, follows(next.copy, after: last.copy) {
                    last = next
                    end += 1
                }
                if start > goals.startIndex { summary += " + " }
                if start == goals.startIndex || goals[previous].namedTarget?.agent != first.agent {
                    summary += nameResolver(first.agent) + " "
                }
                summary += first.description
                if end > start + 1 { summary += "–" + last.description }
            case .generic(let channel, let label, _):
                while end < goals.endIndex,
                      case .generic(channel, label, _) = goals[end].kind {
                    end += 1
                }
                if start > goals.startIndex {
                    summary += goals[previous].namedTarget == nil ? " · " : " + "
                }
                let title = label ?? (channel == .exclusive ? "Agent" : "W-Engine")
                summary += "\(end - start)× \(title)"
            }
            previous = start
            start = end
        }
        return summary
    }

    private static func follows(_ next: PullTarget.Copy, after previous: PullTarget.Copy) -> Bool {
        switch (previous, next) {
        case (.mindscape(let lower), .mindscape(let higher)), (.wEngine(let lower), .wEngine(let higher)):
            return higher == lower + 1
        default:
            return false
        }
    }
}
