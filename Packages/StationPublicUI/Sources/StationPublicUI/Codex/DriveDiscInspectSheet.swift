import StationCore
import StationDesignKit
import SwiftUI

struct DriveDiscInspectSheet: View {
    /// 07.2 sets every card's content 16 pt inside its 1 pt border.
    static let cardInset: CGFloat = 17
    /// The gap that brings SF's own 16.7 pt line at 14 to 07.2's 20 pt body line.
    static let bodyLeading: CGFloat = 3.3

    let discID: Int?
    let discName: String
    let root: PublicRoot

    @State private var picked: DiscSet?
    @State private var read = CodexRead()
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let inputs = station.inputs
        let board = DriveDiscInspectBoard(inputs, id: picked?.id ?? discID, name: picked?.name ?? discName)
        let ordered = deck(inputs)
        let index = ordered.firstIndex { $0.id == board.id }
        let loading = CodexDrawerFixture.matches("08.8d-disc") || (!board.hasWikiText && (board.isLoading || read.loading))

        ScrollViewReader { scroll in
            StationDrawer(.heroPeek, spacing: 14, prefersFull: CodexDrawerFixture.opensFull) {
                VStack(alignment: .leading, spacing: 14) {
                    CodexSavedStatus(offline: inputs.isOffline || inputs.companion.isOffline,
                                     date: board.offlineSavedAt, region: inputs.region)
                    if loading {
                        CodexDiscLoading(name: board.name)
                    } else {
                        hero(board, ordered: ordered, index: index).id("disc.top")
                        if read.failed && !board.hasWikiText {
                            CodexStatusRow(subject: "disc set", offline: inputs.isOffline || inputs.companion.isOffline) {
                                read.retry()
                            }
                        } else {
                            twoPiece(board)
                            fourPiece(board)
                        }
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
                    }
                    if !board.wearers.isEmpty { equipped(board, region: inputs.region) }
                }
            }
            .codexRead($read, resource: board.name, offline: inputs.isOffline) {
                guard !CodexDrawerFixture.matches("08.8d-disc") else { return true }
                await station.loadDriveDisc(id: board.id, name: board.name)
                return station.inputs.companion.driveDisc(id: board.id, name: board.name)?.savedAt != nil
            }
        }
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
            picked = item
        }
    }

    private func hero(_ board: DriveDiscInspectBoard, ordered: [DiscSet], index: Int?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                CodexAssetIcon(url: board.icon, fallback: "", size: 112)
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
        .deckFace(board.id)
        .publicSurface(.slab(shape: .continuous(28), contact: true))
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
        .deckPager(enabled: index != nil && ordered.count > 1) { step in
            guard let index, ordered.indices.contains(index + step) else { return }
            select(ordered[index + step])
        }
        .sensoryFeedback(PublicHaptics.segment, trigger: board.id)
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
        .padding(.horizontal, Self.cardInset)
        .frame(minHeight: 52)
        .publicSurface(CodexSheetStyle.readout)
    }

    private func fourPiece(_ board: DriveDiscInspectBoard) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("4-PIECE").publicText(CodexSheetStyle.kicker)
                Spacer(minLength: 0)
                if let wearer = board.wearers.first(where: { $0.pieces >= 4 }) {
                    HStack(spacing: 6) {
                        PublicSurface(shape: .capsule, paints: [.solid(PublicColor.liveGreen)]).frame(width: 6, height: 6).accessibilityHidden(true)
                        Text("ON \(wearer.name.uppercased())").publicText(CodexSheetStyle.kicker, color: PublicColor.a1Green)
                    }
                }
            }
            CodexProse(paragraphs: board.fourPiece.paragraphs, style: PublicTextStyle(14, color: PublicColor.figureDim),
                       keywordColor: PublicColor.text, leading: Self.bodyLeading)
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
        .codexCard(padding: DriveDiscInspectSheet.cardInset)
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
        .buttonStyle(AgentsPressStyle())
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
                .buttonStyle(AgentsPressStyle())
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

}

private struct DiscPartitionCard: View {
    let flavor: WikiLore?
    let partitions: [DriveDiscCodexEntry.Partition]
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stationTypography) private var typography
    @Environment(\.fontResolutionContext) private var fontContext
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    private static let quote = PublicTextStyle(17, .semibold, tracking: -0.01)
    private static let verseTitle = PublicTextStyle(9, tracking: 0.1, color: PublicColor.faint)
    private static let verse = PublicTextStyle(15, italic: true, color: PublicColor.detail)

    var body: some View {
        let kicker = leading(CodexSheetStyle.kicker, line: 13)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("FLAVOUR").publicText(CodexSheetStyle.kicker)
                Spacer()
                if !partitions.isEmpty { Text("\(partitions.count) PARTITIONS").publicText(CodexSheetStyle.kicker, color: PublicColor.faint) }
            }
            .padding(.vertical, kicker / 2)
            if let flavor {
                let quote = leading(Self.quote, line: 24)
                Text(flavor.pullQuote.text)
                    .publicText(Self.quote)
                    .lineSpacing(quote)
                    .padding(.vertical, quote / 2)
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
                .buttonStyle(AgentsPressStyle())
            }
            if expanded {
                ForEach(Array(partitions.dropFirst().enumerated()), id: \.offset) { _, verse in partition(verse) }
            }
        }
        .codexCard(padding: DriveDiscInspectSheet.cardInset)
    }

    /// The gap that sets SF's own line on aV5W's CSS line box: half sits above the first line and half below the last.
    private func leading(_ style: PublicTextStyle, line: CGFloat) -> CGFloat {
        let font = typography.font(style, scale: scale).resolve(in: fontContext).ctFont
        return max(0, line * min(scale, style.maxScale) - CTFontGetAscent(font) - CTFontGetDescent(font) - CTFontGetLeading(font))
    }

    /// A verse is one block: its lines break where the wiki's `<br />` does, without CodexProse's paragraph gap.
    private func partition(_ verse: DriveDiscCodexEntry.Partition) -> some View {
        let title = leading(Self.verseTitle, line: 12)
        let lines = leading(Self.verse, line: 22)
        let spans = verse.text.paragraphs.enumerated().flatMap { index, line in
            (index == 0 ? [] : [StructuredMechanic.Span(text: "\n", style: .plain)]) + line.spans
        }
        return VStack(alignment: .leading, spacing: 4) {
            Text(verse.title.uppercased()).publicText(Self.verseTitle).padding(.vertical, title / 2)
            CodexProse(paragraphs: [.init(spans: spans)], style: Self.verse, leading: lines).padding(.vertical, lines / 2)
        }
        .padding(.leading, 16)
        .background(alignment: .leading) {
            PublicSurface(shape: .rounded(0), paints: [.solid(PublicColor.white.opacity(PublicInkLevel.rule))]).frame(width: 2)
        }
    }
}
