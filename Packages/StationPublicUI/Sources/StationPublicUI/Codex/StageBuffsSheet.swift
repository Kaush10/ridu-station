import StationCore
import StationDesignKit
import SwiftUI

struct StageBuffsSheet: View {
    let cycleId: String?
    var buffName: String? = nil
    @Environment(PublicStation.self) private var station
    @State private var read = CodexRead()

    var body: some View {
        let inputs = station.inputs
        let board = StageBuffsBoard(inputs, cycleId: cycleId)
        let fixtureLoading = CodexDrawerFixture.matches("08.8d-buffs")
        let loading = fixtureLoading || (board.buffs.isEmpty && (board.isLoading || read.loading))

        ScrollViewReader { scroll in
            StationDrawer(.fitted, spacing: 10, fittedHeightCap: 542) {
                CodexSavedStatus(offline: inputs.isOffline || inputs.companion.isOffline,
                                 date: board.offlineSavedAt, region: inputs.region)
                if loading {
                    CodexBuffsLoading()
                } else {
                    HStack(alignment: .bottom, spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("DEADLY ASSAULT · PICK ONE").publicText(CodexSheetStyle.kicker)
                            Text("Stage buffs").publicText(PublicTextStyle(24, .bold)).accessibilityAddTraits(.isHeader)
                        }
                        Spacer(minLength: 0)
                        if let cycle = board.window {
                            Text(EndgameFormat(region: inputs.region).range(cycle.start, cycle.end))
                                .publicText(PublicTextStyle(11, color: PublicColor.detail))
                        }
                    }
                    .padding(.horizontal, 4)
                    if board.buffs.isEmpty {
                        CodexStatusRow(subject: "stage buffs", offline: inputs.isOffline || inputs.companion.isOffline) {
                            read.retry()
                        }
                    }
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
        .codexRead($read, resource: cycleId, offline: inputs.isOffline) {
            guard !fixtureLoading else { return true }
            if board.buffs.isEmpty || board.window == nil { await station.loadAssaultBriefs() }
            return !StageBuffsBoard(station.inputs, cycleId: cycleId).buffs.isEmpty
        }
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
                if let specialty = buff.suggestedSpecialty {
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
        .publicSurface(CodexSheetStyle.flat(PublicColor.recess.opacity(0.8), shape: .rounded(CodexSheetStyle.cardRadius), glass: .group))
    }

    private var countText: String {
        let count = buff.mechanic.text.firstMatch(of: /(?i)(\d+\/\d+)\s+\w+\s+specialty/)
        return count.map { " ×" + $0.1.replacingOccurrences(of: "/", with: "–") } ?? ""
    }
}
