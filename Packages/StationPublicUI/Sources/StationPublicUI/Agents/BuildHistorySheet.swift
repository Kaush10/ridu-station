import StationCore
import StationDesignKit
import SwiftUI

struct BuildHistorySheet: View {
    let agent: AgentID
    @State private var comparedTo: Date?
    @State private var picks = 0
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let format = EventsFormat(region: station.inputs.region)
        let board = BuildHistoryBoard(station.inputs, agent: agent, comparedTo: comparedTo)
        StationDrawer(.workspace) {
            StationDrawerHeader("Build history", subtitle: board?.agent.name)
            if let board, !board.snapshots.isEmpty {
                HStack(spacing: 8) {
                    baselineMenu(board, format: format)
                    Image(systemName: "arrow.right").publicText(HistoryStyle.arrow)
                    comparedMenu(board, format: format)
                }
                HistorySummary(board: board, format: format)
                if !board.isFirst {
                    BuildSectionHeader(title: "Slot changes")
                    HistorySlotChanges(board: board, format: format)
                }
                BuildSectionHeader(title: "Snapshots")
                HistorySnapshots(board: board, format: format) { snapshot in
                    picks += 1
                    Task { await station.pinBaseline(snapshot) }
                }
            } else {
                Text("No snapshots yet. Each read of this build saves one.").publicText(BuildStyle.body)
            }
        }
        .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: board)
        .sensoryFeedback(PublicHaptics.selection, trigger: picks)
    }

    private func baselineMenu(_ board: BuildHistoryBoard, format: EventsFormat) -> some View {
        Menu {
            ForEach(board.snapshots, id: \.takenAt) { snapshot in
                Button(format.day(snapshot.takenAt), systemImage: snapshot == board.baseline ? "pin.fill" : "pin") {
                    picks += 1
                    Task { await station.pinBaseline(snapshot) }
                }
            }
            if board.isPinned {
                Divider()
                Button("Use the first snapshot", systemImage: "pin.slash") {
                    picks += 1
                    Task { await station.unpinBaseline(of: agent) }
                }
            }
        } label: {
            HistoryMenuLabel(title: "Baseline", value: board.baseline.map { format.day($0.takenAt) } ?? "–",
                             pinned: true)
        }
        .disabled(board.isFirst)
    }

    private func comparedMenu(_ board: BuildHistoryBoard, format: EventsFormat) -> some View {
        Menu {
            ForEach(board.snapshots, id: \.takenAt) { snapshot in
                Button(Self.compared(snapshot, in: board, format: format)) {
                    picks += 1
                    comparedTo = snapshot == board.snapshots.first ? nil : snapshot.takenAt
                }
            }
        } label: {
            HistoryMenuLabel(title: "Compared to",
                             value: board.compared.map { Self.compared($0, in: board, format: format) } ?? "–",
                             pinned: false)
        }
        .disabled(board.isFirst)
    }

    private static func compared(_ snapshot: BuildSnapshot, in board: BuildHistoryBoard, format: EventsFormat) -> String {
        snapshot == board.snapshots.first ? "Now · \(format.day(snapshot.takenAt))" : format.day(snapshot.takenAt)
    }
}

struct HistoryMenuLabel: View {
    let title: String
    let value: String
    let pinned: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 8) {
            if pinned { Image(systemName: "pin.fill").publicText(HistoryStyle.pin) }
            VStack(alignment: .leading, spacing: 0) {
                Text(title).publicText(HistoryStyle.menuTitle)
                Text(value).publicText(HistoryStyle.menuValue).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.up.chevron.down").publicText(HistoryStyle.chevron)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 52)
        .opacity(isEnabled ? 1 : 0.55)
        .background { HistoryStyle.key.equatable() }
        .contentShape(.rect(cornerRadius: 16))
    }
}

struct HistorySummary: View {
    let board: BuildHistoryBoard
    let format: EventsFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                if !board.isFirst, let baseline = board.baseline {
                    grade(format.day(baseline.takenAt), baseline, dim: true)
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.right").publicText(HistoryStyle.summaryArrow)
                        .frame(maxHeight: 32)
                    Spacer(minLength: 8)
                }
                if let compared = board.compared {
                    grade(board.isFirst ? format.day(compared.takenAt) : "Now", compared, dim: false)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Change").publicText(HistoryStyle.caption)
                    if let delta = board.delta, !board.isFirst {
                        Text(BuildFormat.delta(delta))
                            .publicText(HistoryStyle.change.colored(delta >= 0 ? PublicColor.up : PublicColor.down))
                            .frame(height: HistoryStyle.gradeHeight, alignment: .bottom)
                    } else {
                        PublicColor.faint
                            .frame(width: 24, height: 3)
                            .clipShape(Capsule())
                            .frame(height: HistoryStyle.gradeHeight)
                            .accessibilityLabel("No change yet")
                    }
                }
            }
            if board.isFirst {
                VStack(alignment: .leading, spacing: 4) {
                    Text("History starts here").publicText(HistoryStyle.rowTitle)
                    Text("This is \(board.agent.name)'s first snapshot. Each refresh saves another, and slot changes show up here from the next one.")
                        .publicText(HistoryStyle.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { HistoryStyle.well.equatable() }
            } else {
                VStack(spacing: 0) {
                    let rows = lines
                    ForEach(Array(rows.enumerated()), id: \.element.title) { index, line in
                        row(line).overlay(alignment: .bottom) {
                            if index < rows.count - 1 { HistoryStyle.hairline.frame(height: 1) }
                        }
                    }
                }
                .padding(.vertical, 2)
                .padding(.horizontal, 12)
                .background { HistoryStyle.well.equatable() }
            }
        }
        .padding(16)
        .background { BuildStyle.card.equatable() }
    }

    private struct Line {
        let title: String
        let before: String
        let after: String
        let delta: String
        let up: Bool
    }

    private var lines: [Line] {
        var lines: [Line] = []
        if let rolls = board.effectiveRolls {
            let delta = rolls.after - rolls.before
            lines.append(Line(title: "Eff. rolls", before: BuildFormat.rolls(rolls.before), after: BuildFormat.rolls(rolls.after),
                              delta: BuildFormat.delta(delta), up: delta >= 0))
        }
        for change in board.statChanges {
            let percent = change.stat.isPercent
            let sign = change.delta >= 0 ? "+" : "−"
            lines.append(Line(title: BuildFormat.statName(change.stat),
                              before: BuildFormat.value(change.before, percent: percent),
                              after: BuildFormat.value(change.after, percent: percent),
                              delta: sign + BuildFormat.value(change.delta.magnitude, percent: percent),
                              up: change.delta >= 0))
        }
        return lines
    }

    private func grade(_ title: String, _ snapshot: BuildSnapshot, dim: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).publicText(HistoryStyle.caption)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(snapshot.numbers?.tier.rawValue ?? "–")
                    .publicText(HistoryStyle.tier.colored(dim ? HistoryStyle.dimGrade : PublicColor.text))
                if let numbers = snapshot.numbers {
                    Text(BuildFormat.rolls(numbers.effectiveRolls))
                        .publicText(HistoryStyle.tierRolls.colored(dim ? HistoryStyle.dimGrade : PublicColor.text))
                }
            }
            .frame(height: HistoryStyle.gradeHeight, alignment: .bottom)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ line: Line) -> some View {
        HStack(spacing: 0) {
            Text(line.title).publicText(HistoryStyle.rowName).frame(maxWidth: .infinity, alignment: .leading)
            Text("\(line.before) → \(Text(line.after).fontWeight(.semibold).foregroundStyle(PublicColor.text))")
                .publicText(HistoryStyle.rowValues)
                .lineLimit(1)
                .frame(width: 140, alignment: .trailing)
            Text(line.delta)
                .publicText(HistoryStyle.rowDelta.colored(line.up ? PublicColor.up : PublicColor.down))
                .frame(width: 64, alignment: .trailing)
        }
        .frame(minHeight: 38)
        .accessibilityElement(children: .combine)
    }
}

struct HistorySlotChanges: View {
    let board: BuildHistoryBoard
    let format: EventsFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if board.slots.isEmpty {
                Text("No disc changed between these snapshots.").publicText(HistoryStyle.body).padding(4)
            }
            ForEach(board.slots, id: \.change.slot) { story in
                VStack(alignment: .leading, spacing: story.change.kind == .leveled ? 6 : 10) {
                    HStack {
                        Text(title(story)).publicText(HistoryStyle.changeTitle)
                        Spacer(minLength: 8)
                        if let delta = story.change.effectiveRollsDelta {
                            Text(BuildFormat.delta(delta))
                                .publicText(HistoryStyle.changeDelta.colored(delta >= 0 ? PublicColor.up : PublicColor.down))
                        }
                    }
                    if story.change.kind == .leveled {
                        if let stat = story.newRollOn {
                            Text("The new roll landed on \(BuildFormat.statName(stat))").publicText(HistoryStyle.body)
                        }
                    } else {
                        HStack(spacing: 10) {
                            disc(story.change.before, set: story.beforeSet, rolls: story.change.effectiveRollsBefore)
                                .opacity(0.55)
                            Image(systemName: "arrow.right").publicText(HistoryStyle.arrow)
                            disc(story.change.after, set: story.afterSet, rolls: story.change.effectiveRollsAfter)
                        }
                    }
                }
                .padding(12)
                .background { HistoryStyle.well.equatable() }
                .accessibilityElement(children: .combine)
                if let moved = story.movedTo {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(moved.name) equipped it on \(format.day(moved.at))").publicText(HistoryStyle.changeTitle)
                        if let before = board.baseline?.numbers?.tier, let now = board.compared?.numbers?.tier, before > now {
                            Text("Swap it back in game to get \(before.rawValue) again.").publicText(HistoryStyle.body)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { HistoryStyle.well.equatable() }
                    .accessibilityElement(children: .combine)
                }
            }
            if let unchanged = HistoryWords.unchanged(board.unchanged), !board.slots.isEmpty {
                Text(unchanged).publicText(HistoryStyle.footnote).padding(.horizontal, 4).padding(.top, 2)
            }
        }
        .padding(12)
        .background { BuildStyle.card.equatable() }
    }

    private func title(_ story: BuildHistoryBoard.SlotStory) -> String {
        let slot = "Slot \(story.change.slot.rawValue)"
        if let moved = story.movedTo { return "\(slot) · moved to \(moved.name)" }
        switch story.change.kind {
        case .leveled: return "\(slot) · +\(story.change.before?.level ?? 0) → +\(story.change.after?.level ?? 0)"
        case .equipped: return "\(slot) · equipped"
        case .removed: return "\(slot) · removed"
        case .swapped: return "\(slot) · swapped"
        }
    }

    private func disc(_ disc: DriveDisc?, set: String?, rolls: Double?) -> some View {
        HStack(spacing: 8) {
            if let disc {
                AgentsDiscGlyph(set: set ?? "", size: 26)
                    .frame(width: 32, height: 32)
                    .background { HistoryStyle.glyphWell.equatable() }
                VStack(alignment: .leading, spacing: 0) {
                    Text(set ?? "").publicText(HistoryStyle.discSet).lineLimit(1).minimumScaleFactor(0.75)
                    Text("\(BuildFormat.mainName(disc.main.stat)) \(BuildFormat.amount(disc.main))\(rolls.map { " · \(BuildFormat.rolls($0))" } ?? "")")
                        .publicText(HistoryStyle.discMain)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            } else {
                Text("Empty").publicText(HistoryStyle.discSet)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum HistoryWords {
    static func unchanged(_ slots: [DiscSlot]) -> String? {
        let numbers = slots.map(\.rawValue).sorted()
        guard let first = numbers.first, let last = numbers.last else { return nil }
        if numbers.count == 1 { return "Slot \(first) unchanged" }
        if numbers.count >= 3, last - first == numbers.count - 1 { return "Slots \(first) to \(last) unchanged" }
        let list = numbers.dropLast().map(String.init).joined(separator: ", ")
        return "Slots \(list) and \(last) unchanged"
    }
}

struct HistorySnapshots: View {
    let board: BuildHistoryBoard
    let format: EventsFormat
    let pin: (BuildSnapshot) -> Void

    var body: some View {
        VStack(spacing: 4) {
            ForEach(board.snapshots, id: \.takenAt) { snapshot in
                let isBaseline = snapshot == board.baseline && !board.isFirst
                let isNow = snapshot == board.snapshots.first
                let lit = isNow || isBaseline
                HStack(spacing: 10) {
                    Text(format.day(snapshot.takenAt))
                        .publicText(isBaseline ? HistoryStyle.dateBaseline : HistoryStyle.date.colored(lit ? PublicColor.text : PublicColor.figureDim))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if isBaseline {
                        HStack(spacing: 5) {
                            Image(systemName: "pin.fill").publicText(HistoryStyle.baselinePin)
                            Text("Baseline").publicText(HistoryStyle.baselineTag)
                        }
                    } else if isNow {
                        Text(board.isFirst ? "Now · first" : "Now").publicText(HistoryStyle.nowTag)
                    }
                    Text("\(Text(snapshot.numbers?.tier.rawValue ?? "–").fontWeight(.bold).italic()) \(snapshot.numbers.map { BuildFormat.rolls($0.effectiveRolls) } ?? "")")
                        .publicText(HistoryStyle.snapshotGrade.colored(lit ? PublicColor.text : PublicColor.detail))
                        .frame(width: 84, alignment: .trailing)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 48)
                .background {
                    if isBaseline { HistoryStyle.lifted.equatable() }
                }
                .contentShape(.rect(cornerRadius: 14))
                .contextMenu {
                    if !isBaseline, !board.isFirst {
                        Button("Use as baseline", systemImage: "pin") { pin(snapshot) }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(isBaseline ? .isSelected : [])
            }
        }
        .padding(8)
        .background { BuildStyle.card.equatable() }
    }
}

enum HistoryStyle {
    static let menuTitle = PublicTextStyle(11, color: PublicColor.detail)
    static let menuValue = PublicTextStyle(15, .semibold)
    static let pin = PublicTextStyle(14, color: PublicColor.text, maxScale: 1.2)
    static let chevron = PublicTextStyle(11, .semibold, color: PublicColor.detail, maxScale: 1.2)
    static let arrow = PublicTextStyle(14, .semibold, color: PublicColor.muted, maxScale: 1.2)
    static let summaryArrow = PublicTextStyle(18, .semibold, color: AgentsStyle.historyArrow, maxScale: 1.2)

    static let caption = PublicTextStyle(12, color: PublicColor.muted)
    static let tier = PublicTextStyle(28, .heavy, italic: true, maxScale: 1.2)
    static let tierRolls = PublicTextStyle(17, .semibold, tabular: true, maxScale: 1.3)
    static let dimGrade = AgentsStyle.gradeWeak
    static let gradeHeight: CGFloat = 36
    static let change = PublicTextStyle(24, .bold, expanded: true, tabular: true, maxScale: 1.2)
    static let rowName = PublicTextStyle(14, color: PublicColor.detail)
    static let rowValues = PublicTextStyle(14, tabular: true, color: PublicColor.muted, maxScale: 1.3)
    static let rowDelta = PublicTextStyle(14, .semibold, tabular: true, maxScale: 1.3)
    static let rowTitle = PublicTextStyle(15, .semibold)
    static let body = PublicTextStyle(13, color: PublicColor.detail)

    static let changeTitle = PublicTextStyle(13, .semibold)
    static let changeDelta = PublicTextStyle(14, .bold, tabular: true, maxScale: 1.3)
    static let discSet = PublicTextStyle(12, color: PublicColor.detail)
    static let discMain = PublicTextStyle(14, .semibold, tabular: true, maxScale: 1.3)
    static let footnote = PublicTextStyle(12, color: PublicColor.muted)

    static let date = PublicTextStyle(15)
    static let dateBaseline = PublicTextStyle(15, .semibold)
    static let nowTag = PublicTextStyle(13, color: PublicColor.muted)
    static let baselinePin = PublicTextStyle(11, color: PublicColor.text, maxScale: 1.2)
    static let baselineTag = PublicTextStyle(13, .medium)
    static let snapshotGrade = PublicTextStyle(15, tabular: true, maxScale: 1.3)

    static let key = PublicSurface.metalKey(shape: .rounded(16))
    static let well = PublicSurface.well(radius: 14)
    static let glyphWell = PublicSurface.well(radius: 16)
    static let lifted = PublicSurface.metalKey(shape: .rounded(14))
    static let hairline = Color(rgba: 0xFFFFFF0D)
}
