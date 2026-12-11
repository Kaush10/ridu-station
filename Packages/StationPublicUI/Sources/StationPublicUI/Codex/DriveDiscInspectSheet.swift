import StationCore
import StationDesignKit
import SwiftUI

struct DriveDiscInspectSheet: View {
    let discID: Int?
    let discName: String
    let root: PublicRoot

    @State private var picked: DiscSet?
    @State private var attempt = 0
    @State private var loaded = false
    @State private var failures = 0
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let inputs = station.inputs
        let board = DriveDiscInspectBoard(inputs, id: picked?.id ?? discID, name: picked?.name ?? discName)
        let ordered = deck(inputs)
        let index = ordered.firstIndex { $0.id == board.id }
        let loading = CodexDrawerFixture.matches("08.8d-disc") || (!board.hasWikiText && (board.isLoading || !loaded))

        ScrollViewReader { scroll in
            StationDrawer(.heroPeek, spacing: 14, prefersFull: CodexDrawerFixture.opensFull) {
                VStack(alignment: .leading, spacing: 14) {
                    if let saved = board.offlineSavedAt {
                        CodexOfflinePill(reference: CodexSheetStyle.savedReference(saved, region: inputs.region))
                    }
                    hero(board, ordered: ordered, index: index, loading: loading)
                        .id("disc.top")
                    if loading {
                        loadingCard
                    } else {
                        twoPiece(board)
                        fourPiece(board)
                    }
                }
                .stationHero()
                .animation(PublicMotion.headFade, value: loading)

                if !loading {
                    if let partner = board.partner {
                        partnerRow(partner, inputs: inputs) {
                            select(partner)
                            scroll.scrollTo("disc.top", anchor: .top)
                        }
                    }
                    if board.flavor != nil || !board.partitions.isEmpty {
                        DiscPartitionCard(flavor: board.flavor, partitions: board.partitions)
                            .id(board.id)
                    } else if !board.hasWikiText {
                        CodexUnreadCard(heading: "DISC SET · FROM THE WIKI", subject: "disc set", loading: false,
                                        offline: inputs.isOffline || inputs.companion.isOffline) { attempt += 1 }
                    }
                    if !board.wearers.isEmpty { equipped(board, region: inputs.region) }
                }
            }
            .presentationBackground { CodexSheetStyle.drawerGround }
            .task(id: Read(id: board.id, attempt: attempt, offline: inputs.isOffline)) {
                guard !CodexDrawerFixture.matches("08.8d-disc") else { return }
                await station.loadDriveDisc(id: board.id, name: board.name)
                guard !Task.isCancelled else { return }
                if attempt == 1,
                   station.inputs.companion.driveDisc(id: board.id, name: board.name)?.savedAt == nil {
                    failures += 1
                }
                loaded = true
            }
        }
        .sensoryFeedback(PublicHaptics.failure, trigger: failures)
        .task(id: inputs.uid) {
            if inputs.uid != nil, inputs.roster?.builtAgents.isEmpty ?? true { await station.readAgents() }
        }
    }

    private func deck(_ inputs: PublicInputs) -> [DiscSet] {
        let roster = inputs.roster ?? AgentRoster()
        let sets = inputs.catalog.discSets.map { ($0, CodexInventory.discSetWearers(for: $0.id, in: roster).count) }
        let worn = sets.filter { $0.1 > 0 }
        let selectedID = picked?.id ?? discID
        let pool = worn.contains { $0.0.id == selectedID } ? worn : sets
        return pool.sorted { a, b in
            a.1 == b.1 ? a.0.name.localizedStandardCompare(b.0.name) == .orderedAscending : a.1 > b.1
        }.map(\.0)
    }

    private func select(_ item: DiscSet) {
        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) {
            loaded = false
            attempt = 0
            picked = item
        }
    }

    private func hero(_ board: DriveDiscInspectBoard, ordered: [DiscSet], index: Int?, loading: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                CodexAssetIcon(url: loading ? nil : board.icon, fallback: "", size: 112)
                    .clipShape(Circle())
                    .frame(width: 124, height: 124)
                    .publicSurface(.well(radius: PublicRadius.slab))
                VStack(alignment: .leading, spacing: 7) {
                    Text("DRIVE DISC · ON \(board.wearers.count) AGENT\(board.wearers.count == 1 ? "" : "S")")
                        .publicText(PublicTextStyle(10, tracking: 0.12, color: PublicColor.figureDim.opacity(0.7)))
                    Text(board.name)
                        .publicText(PublicTextStyle(24, .bold, tracking: -0.01))
                        .accessibilityAddTraits(.isHeader)
                    if let domain = board.domain {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("FARM IN").publicText(PublicTextStyle(9, tracking: 0.1, color: PublicColor.faint))
                            Text(domain.rawValue).publicText(PublicTextStyle(13, .medium, color: PublicColor.figureDim))
                        }
                        .accessibilityIdentifier("driveDisc.domainChip")
                    }
                    if let first = board.wearers.first {
                        let others = board.wearers.dropFirst().filter { $0.pieces == 2 }.count
                        HStack(spacing: 6) {
                            Text("\(first.pieces)pc on \(first.name)").publicText(PublicTextStyle(13, .semibold))
                            if others > 0 { Text("· 2pc on \(others)").publicText(CodexStyle.muted) }
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Text(board.wearers.isEmpty ? "DRIVE DISC CATALOG" : "ON YOUR AGENTS · MOST WORN")
                    .publicText(PublicTextStyle(10, tracking: 0.12, color: PublicColor.muted))
                Spacer(minLength: 4)
                if let index {
                    Text(String(format: "‹ %02d / %02d ›", index + 1, ordered.count))
                        .publicText(PublicTextStyle(11, tracking: 0.06, tabular: true, color: PublicColor.a1Green))
                }
            }
            .padding(.top, 2)
        }
        .padding(14)
        .background { PublicSlabBacking(cornerRadius: 28, contact: true) }
        .padding(.trailing, 12)
        .background(alignment: .trailing) {
            if let index, ordered.indices.contains(index + 1) {
                let next = ordered[index + 1]
                CodexAssetIcon(url: station.inputs.remoteArt ? CodexArtwork.discFace(for: next) : nil,
                               fallback: "", size: 52)
                    .opacity(0.55)
                    .frame(width: 38, height: 130, alignment: .leading)
                    .publicSurface(CodexSheetStyle.flat(PublicColor.sidebarGround, shape: .rounded(PublicRadius.well)))
                    .clipped()
            }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
            guard let index, abs(drag.translation.width) > abs(drag.translation.height) else { return }
            let next = index + (drag.translation.width < 0 ? 1 : -1)
            if ordered.indices.contains(next) { select(ordered[next]) }
        })
        .accessibilityAdjustableAction { direction in
            guard let index else { return }
            let next = direction == .increment ? index + 1 : index - 1
            if ordered.indices.contains(next) { select(ordered[next]) }
        }
    }

    private var loadingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            CodexLoadingRows(widths: [0.45]).padding(16).frame(minHeight: 52)
                .publicSurface(CodexSheetStyle.flat(PublicColor.lcdGlass, shape: .rounded(PublicRadius.drawerTile)))
            CodexLoadingRows().frame(minHeight: 92).codexCard()
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading disc set…").publicText(CodexStyle.muted)
            }
        }
    }

    private func twoPiece(_ board: DriveDiscInspectBoard) -> some View {
        HStack(spacing: 8) {
            Text("2-PIECE").publicText(PublicTextStyle(10, tracking: 0.12, color: PublicColor.a1Green.opacity(0.56)))
            Spacer(minLength: 0)
            if let stat = board.twoPieceStat {
                Text(BuildFormat.mainName(stat.stat))
                    .publicText(PublicTextStyle(13, color: PublicColor.a1Green.opacity(0.7)))
                let value = stat.value.formatted(.number.precision(.fractionLength(0...2)).locale(CodexFormat.locale))
                Text("+\(value)\(stat.stat.isPercent ? "%" : "")")
                    .publicText(PublicTextStyle(24, .bold, tabular: true, color: PublicColor.a1Green))
            } else {
                Text(board.twoPiece.text.isEmpty ? "–" : board.twoPiece.text)
                    .publicText(PublicTextStyle(14, .semibold, color: PublicColor.a1Green))
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .publicSurface(CodexSheetStyle.flat(PublicColor.lcdGlass, shape: .rounded(PublicRadius.drawerTile)))
    }

    private func fourPiece(_ board: DriveDiscInspectBoard) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("4-PIECE").publicText(CodexSheetStyle.kicker)
                Spacer(minLength: 0)
                if let wearer = board.wearers.first(where: { $0.pieces >= 4 }) {
                    Text("ON \(wearer.name.uppercased())").publicText(CodexSheetStyle.kicker, color: PublicColor.a1Green)
                }
            }
            CodexProse(paragraphs: board.fourPiece.paragraphs, style: PublicTextStyle(14, color: PublicColor.figureDim))
            if let stacks = stackValues(in: board.fourPiece.text) {
                EndgameHairline()
                HStack(spacing: 8) {
                    Text("AT \(stacks.count) STACKS").publicText(PublicTextStyle(9, tracking: 0.1, color: PublicColor.faint))
                    Spacer(minLength: 0)
                    stackFigure(stacks.crit, label: "CRIT Rate")
                    stackFigure(stacks.sheer, label: "Sheer DMG")
                }
            }
        }
        .codexCard()
    }

    private func stackValues(in text: String) -> (count: Int, crit: Double, sheer: Double)? {
        let critPattern = /(?i)CRIT Rate[^.0-9]*(\d+(?:\.\d+)?)%[^.]*?stack(?:ing)?\s+up\s+to\s+(\d+)/
        let sheerPattern = /(?i)Sheer DMG[^.0-9]*(\d+(?:\.\d+)?)%/
        guard let critMatch = text.firstMatch(of: critPattern), let perStack = Double(critMatch.1),
              let count = Int(critMatch.2), let sheerMatch = text.firstMatch(of: sheerPattern),
              let sheer = Double(sheerMatch.1) else { return nil }
        return (count, Double(count) * perStack, sheer)
    }

    private func stackFigure(_ percentage: Double, label: String) -> some View {
        HStack(spacing: 5) {
            Text("+\(percentage.formatted(.number.precision(.fractionLength(0...2))))%")
                .publicText(PublicTextStyle(15, .bold, tabular: true, color: PublicColor.a1Green))
            Text(label).publicText(PublicTextStyle(12, color: PublicColor.detail))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func partnerRow(_ partner: DiscSet, inputs: PublicInputs, action: @escaping () -> Void) -> some View {
        let ownerCount = CodexInventory.discSetWearers(for: partner.id, in: inputs.roster ?? AgentRoster()).count
        return Button(action: action) {
            HStack(spacing: 12) {
                CodexAssetIcon(url: inputs.remoteArt ? CodexArtwork.discFace(for: partner) : nil, fallback: "", size: 48)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("SAME DOMAIN · PAIRED IN STAGE")
                        .publicText(PublicTextStyle(9, tracking: 0.1, color: PublicColor.faint))
                    Text(partner.name).publicText(PublicType.rowTitleLarge)
                    Text("2pc \(partner.twoPiece.text) · on \(ownerCount) of your agents").publicText(CodexStyle.detail)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").publicText(CodexStyle.muted)
            }
            .padding(.vertical, 12)
            .padding(.trailing, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("driveDisc.partner")
    }

    private func equipped(_ board: DriveDiscInspectBoard, region: ServerRegion) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("EQUIPPED BY · \(board.wearers.count)").publicText(CodexSheetStyle.kicker)
                Spacer(minLength: 4)
                if let date = board.rosterReadAt {
                    let stamp = CachedFormatters.shared.date(date, format: "EEE d MMM", locale: CodexFormat.locale, timeZone: region.timeZone)
                    Text("HoYoLAB · \(stamp)").publicText(PublicTextStyle(12, color: PublicColor.faint))
                }
            }
            .padding(.bottom, 6)
            ForEach(board.wearers) { wearer in
                Button { navigation.presentBuild(of: wearer.id, on: root) } label: {
                    HStack(spacing: 12) {
                        CodexAssetIcon(url: wearer.art, fallback: String(wearer.name.prefix(1)), size: 40)
                            .publicSurface(CodexSheetStyle.face)
                            .clipShape(Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(wearer.name).publicText(PublicType.rowTitleLarge)
                            Text(wearerLine(wearer)).publicText(CodexStyle.detail)
                        }
                        Spacer(minLength: 0)
                        Text("Open build").publicText(PublicTextStyle(14, .semibold))
                        Image(systemName: "chevron.right").publicText(CodexStyle.muted)
                    }
                    .frame(minHeight: 60)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("driveDisc.build.\(wearer.id.rawValue)")
                if wearer.id != board.wearers.last?.id { EndgameHairline() }
            }
        }
    }

    private func wearerLine(_ wearer: DriveDiscInspectBoard.Wearer) -> String {
        let slots = wearer.slots.map { String($0.rawValue) }.joined(separator: " ")
        let grade = station.agentsBoard.agents.first(where: { $0.id == wearer.id })?.tier?.rawValue
        return ["\(wearer.pieces)pc", slots.isEmpty ? nil : "slots \(slots)", grade ?? wearer.level.map { "Lv \($0)" },
                grade == nil ? wearer.mindscape.map { "M\($0)" } : nil].compactMap(\.self).joined(separator: " · ")
    }

    private struct Read: Hashable {
        let id: Int?
        let attempt: Int
        let offline: Bool
    }
}

private struct DiscPartitionCard: View {
    let flavor: WikiLore?
    let partitions: [DriveDiscCodexEntry.Partition]
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("FLAVOUR").publicText(CodexSheetStyle.kicker)
                Spacer()
                if !partitions.isEmpty { Text("\(partitions.count) PARTITIONS").publicText(CodexSheetStyle.kicker, color: PublicColor.faint) }
            }
            if let flavor {
                Text(flavor.pullQuote.text)
                    .publicText(PublicTextStyle(17, .semibold, tracking: -0.01))
                    .lineSpacing(3)
            }
            if let first = partitions.first { partition(first) }
            if partitions.count > 1 {
                Button {
                    withAnimation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text(expanded ? "Show less" : "\(partitions.count - 1) more partitions")
                            .publicText(PublicTextStyle(15, .semibold, color: PublicColor.detail))
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .publicText(CodexStyle.muted)
                    }
                    .frame(minHeight: 32)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            if expanded {
                ForEach(Array(partitions.dropFirst().enumerated()), id: \.offset) { _, verse in partition(verse) }
            }
        }
        .codexCard()
    }

    private func partition(_ verse: DriveDiscCodexEntry.Partition) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verse.title.uppercased()).publicText(PublicTextStyle(9, tracking: 0.1, color: PublicColor.faint))
            CodexProse(paragraphs: verse.text.paragraphs, style: PublicTextStyle(15, color: PublicColor.detail))
        }
        .padding(.leading, 14)
    }
}
