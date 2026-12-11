import StationCore
import StationDesignKit
import SwiftUI

struct StageBuffsSheet: View {
    let cycleId: String?
    var buffName: String? = nil
    @Environment(PublicStation.self) private var station
    @State private var attempt = 0
    @State private var finished = false
    @State private var failures = 0

    var body: some View {
        let inputs = station.inputs
        let board = StageBuffsBoard(inputs, cycleId: cycleId)
        let fixtureLoading = CodexDrawerFixture.matches("08.8d-buffs")
        let loading = fixtureLoading || (board.buffs.isEmpty && (board.isLoading || !finished))

        ScrollViewReader { scroll in
            StationDrawer(.fitted, spacing: 10, fittedHeightCap: 542) {
                header(board, region: inputs.region, loading: loading)
                if loading {
                    ForEach(0..<3, id: \.self) { _ in skeleton }
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Loading stage buffs…").publicText(CodexStyle.muted)
                    }
                } else if board.buffs.isEmpty {
                    CodexUnreadCard(heading: "STAGE BUFFS", subject: "stage buffs", loading: false,
                                    offline: inputs.isOffline || inputs.companion.isOffline) { attempt += 1 }
                } else {
                    ForEach(board.buffs) { buff in StageBuffCard(buff: buff).id(buff.id) }
                }
            }
            .task(id: board.buffs.map(\.id)) {
                guard let buffName, let target = board.buffs.first(where: { $0.name == buffName }) else { return }
                await Task.yield()
                scroll.scrollTo(target.id, anchor: .top)
            }
        }
        .animation(PublicMotion.headFade, value: loading)
        .sensoryFeedback(PublicHaptics.failure, trigger: failures)
        .task(id: Reload(attempt: attempt, offline: inputs.isOffline)) {
            guard !fixtureLoading else { return }
            if board.window == nil || attempt > 0 { await station.loadAssaultBriefs() }
            guard !Task.isCancelled else { return }
            if attempt == 1, StageBuffsBoard(station.inputs, cycleId: cycleId).buffs.isEmpty { failures += 1 }
            finished = true
        }
    }

    private func header(_ board: StageBuffsBoard, region: ServerRegion, loading: Bool) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("DEADLY ASSAULT · PICK ONE").publicText(CodexSheetStyle.kicker)
                Text("Stage buffs")
                    .publicText(PublicTextStyle(24, .bold))
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            if loading {
                CodexLoadingRows(widths: [1]).frame(width: 74, height: 8)
            } else if let saved = board.offlineSavedAt {
                Text(CodexSheetStyle.savedReference(saved, region: region))
                    .publicText(PublicTextStyle(11, color: PublicColor.detail))
                    .multilineTextAlignment(.trailing)
            } else if let cycle = board.window {
                Text(EndgameFormat(region: region).range(cycle.start, cycle.end))
                    .publicText(PublicTextStyle(11, color: PublicColor.detail))
            }
        }
        .padding(.horizontal, 4)
    }

    private var skeleton: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Color.clear.frame(width: 32, height: 32)
                    .publicSurface(CodexSheetStyle.flat(PublicColor.bezel, shape: .rounded(PublicRadius.well)))
                CodexLoadingRows(widths: [0.5])
            }
            CodexLoadingRows(widths: [1, 0.78])
        }
        .codexCard(padding: 14, opacity: 0.8)
    }

    private struct Reload: Hashable {
        let attempt: Int
        let offline: Bool
    }
}

private struct StageBuffCard: View {
    let buff: StageBuffsBoard.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                CodexAssetIcon(url: buff.iconURL, fallback: String(buff.name.prefix(1)), size: 32)
                Text(buff.name).publicText(PublicType.rowTitleLarge)
                Spacer(minLength: 4)
                if let specialty {
                    HStack(spacing: 5) {
                        CodexAssetIcon(url: CodexArtwork.icon(for: specialty), fallback: "·", size: 15)
                        Text(specialty.rawValue + countText).publicText(PublicTextStyle(12, .semibold))
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 9)
                    .frame(minHeight: 24)
                    .publicSurface(CodexSheetStyle.flat(PublicColor.bezel, shape: .capsule))
                }
            }
            CodexProse(paragraphs: buff.mechanic.paragraphs, style: PublicTextStyle(13, color: PublicColor.figureDim))
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(CodexSheetStyle.flat(PublicColor.recess.opacity(0.8), shape: .rounded(CodexSheetStyle.cardRadius)))
    }

    private var specialty: Specialty? {
        let words = buff.mechanic.text.split(whereSeparator: { !$0.isLetter })
        return CodexStyle.filterSpecialties.first { item in
            words.contains { $0.caseInsensitiveCompare(item.rawValue) == .orderedSame }
        }
    }

    private var countText: String {
        let count = buff.mechanic.text.firstMatch(of: /(?i)(\d+\/\d+)\s+\w+\s+specialty/)
        return count.map { " ×" + $0.1.replacingOccurrences(of: "/", with: "–") } ?? ""
    }
}
