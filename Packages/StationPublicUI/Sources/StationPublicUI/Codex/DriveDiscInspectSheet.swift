import StationCore
import StationDesignKit
import SwiftUI

private extension CodexSheetStyle {
    static func discCard(radius: CGFloat) -> PublicSurface {
        var card = PublicSurface.slab(shape: .continuous(radius))
        card.shadows.removeAll { !$0.inset && $0.blur > 0 }
        card.shadows.append(.outer(0, 4, 8, -3, PublicColor.black.opacity(0.32)))
        return card
    }
}

struct DriveDiscInspectSheet: View {
    let discID: Int?
    let discName: String
    let root: PublicRoot
    var onWearer: ((AgentID) -> Void)?

    @State private var browsing: (set: DiscSet, deck: DriveDiscDeck)?
    @State private var read = CodexRead()
    @State private var boardMemo = DriveDiscInspectBoard.Memo()
    @State private var deckMemo = DriveDiscDeck.Memo()
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let inputs = station.inputs
        let board = boardMemo.value(for: inputs, id: browsing?.set.id ?? discID, name: browsing?.set.name ?? discName)
        let deck = browsing?.deck ?? deckMemo.value(for: inputs, startingAt: board.id)
        let hasTwo = board.twoPieceStat != nil || !board.twoPiece.text.isEmpty
        let hasFour = !board.fourPiece.text.isEmpty
        let readingWiki = !board.hasWikiText && (board.isLoading || read.loading)
        let failed = read.failed && !board.hasWikiText && !board.isLoading
        let loading = CodexDrawerFixture.matches("08.8d-disc")
            || (!hasTwo && !hasFour && readingWiki)

        ScrollViewReader { scroll in
            StationDrawer(.heroPeek, spacing: 14, prefersFull: CodexDrawerFixture.opensFull) {
                VStack(alignment: .leading, spacing: 20) {
                    if loading {
                        CodexDiscLoading(name: board.name)
                    } else {
                        hero(board, deck: deck).id("disc.top")
                        if hasTwo || hasFour {
                            VStack(spacing: 8) {
                                if hasTwo { twoPiece(board) }
                                if hasFour { fourPiece(board) }
                            }
                        }
                        if failed && !hasTwo && !hasFour { retryRow }
                    }
                }
                .stationHero()
                .animation(PublicMotion.headFade, value: loading)

                if !loading {
                    if readingWiki {
                        CodexLoadingStatus(subject: "disc wiki details")
                    } else if failed && (hasTwo || hasFour) {
                        retryRow
                    }
                    if board.flavor != nil || !board.partitions.isEmpty {
                        DiscPartitionCard(flavor: board.flavor, partitions: board.partitions)
                            .id(board.id)
                    }
                    if let partner = board.partner {
                        partnerRow(partner, inputs: inputs) {
                            select(partner, in: deck.including(partner, in: inputs))
                            scroll.scrollTo("disc.top", anchor: .top)
                        }
                    }
                    if !board.wearers.isEmpty { equipped(board) }
                }
            }
            .codexRead($read, resource: board.name, offline: inputs.isOffline) {
                guard !CodexDrawerFixture.matches("08.8d-disc") else { return true }
                await station.loadDriveDisc(id: board.id, name: board.name)
                return station.inputs.companion.driveDisc(id: board.id, name: board.name)?.savedAt != nil
            }
        }
        .sensoryFeedback(PublicHaptics.segment, trigger: browsing?.set.id)
        .task(id: inputs.uid) {
            if inputs.uid != nil, inputs.roster?.builtAgents.isEmpty ?? true { await station.readAgents() }
        }
    }

    private var retryRow: some View {
        CodexStatusRow(subject: "disc wiki details") {
            read.retry()
        }
    }

    private func select(_ item: DiscSet, in deck: DriveDiscDeck) {
        withAnimation(PublicMotion.reducedToFade(PublicMotion.land, reduceMotion)) {
            browsing = (item, deck)
        }
    }

    private func hero(_ board: DriveDiscInspectBoard, deck: DriveDiscDeck) -> some View {
        let index = deck.sets.firstIndex { $0.id == board.id }
        func page(_ step: Int) {
            guard let index, deck.sets.indices.contains(index + step) else { return }
            select(deck.sets[index + step], in: deck)
        }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                CodexAssetIcon(url: board.icon, fallback: "", size: 112)
                    .clipShape(Circle())
                    .frame(width: 124, height: 124)
                    .publicSurface(.well(radius: PublicRadius.slab))
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        if board.wearers.isEmpty && station.inputs.readingEquipment {
                            Text("DRIVE DISC")
                            PublicLoadingIndicator("Reading equipped agents")
                        } else if board.wearers.isEmpty && station.inputs.equipmentUnavailable {
                            Text("DRIVE DISC · EQUIPMENT UNAVAILABLE")
                        } else {
                            Text("DRIVE DISC · ON \(board.wearers.count) AGENT\(board.wearers.count == 1 ? "" : "S")")
                        }
                    }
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
            .deckFace(board.id)
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
            .accessibilityValue(index.map { "\($0 + 1) of \(deck.sets.count)" } ?? "")
            .deckPager(enabled: index != nil && deck.sets.count > 1, page: page)
            Text(deck.wornOnly ? "MOST WORN" : "DRIVE DISC CATALOG")
                .publicText(PublicTextStyle(10, tracking: 0.10, color: PublicColor.detail))
        }
        .padding(14)
        .publicSurface(CodexSheetStyle.discCard(radius: 28))
    }

    private func twoPiece(_ board: DriveDiscInspectBoard) -> some View {
        HStack(spacing: 12) {
            Text("2-PIECE").publicText(CodexSheetStyle.kicker).fixedSize()
            Spacer(minLength: 0)
            Text(board.twoPieceStat.map(BuildFormat.bonus) ?? board.twoPiece.text)
                .publicText(PublicType.rowTitleLarge, color: CodexSheetStyle.litGreen)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 52)
        .publicSurface(CodexSheetStyle.readout)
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
        .codexCard(CodexSheetStyle.readout)
    }

    private static let critStackPattern = /(?i)CRIT Rate[^.0-9]*(\d+(?:\.\d+)?)%[^.]*?stack(?:ing)?\s+up\s+to\s+(\d+)/
    private static let sheerStackPattern = /(?i)Sheer DMG[^.0-9]*(\d+(?:\.\d+)?)%/

    private func stackValues(in text: String) -> (count: Int, crit: Double, sheer: Double)? {
        guard let critMatch = text.firstMatch(of: Self.critStackPattern), let perStack = Double(critMatch.1),
              let count = Int(critMatch.2), let sheerMatch = text.firstMatch(of: Self.sheerStackPattern),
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
                    let unknown = ownerCount == 0 && (inputs.readingEquipment || inputs.equipmentUnavailable)
                    let usage = unknown ? "" : " · on \(ownerCount) of your agents"
                    Text("2pc \(partner.twoPiece.text)\(usage)").publicText(CodexStyle.detail)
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

    private func equipped(_ board: DriveDiscInspectBoard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("EQUIPPED BY · \(board.wearers.count)").publicText(CodexSheetStyle.kicker)
                .padding(.bottom, 6)
            ForEach(board.wearers) { wearer in
                Button {
                    if let onWearer { onWearer(wearer.id) }
                    else { navigation.presentBuild(of: wearer.id, on: root) }
                } label: {
                    HStack(spacing: 12) {
                        CodexAssetIcon(url: wearer.art, fallback: String(wearer.name.prefix(1)), size: 40)
                            .publicSurface(CodexSheetStyle.face)
                            .clipShape(Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(wearer.name).publicText(PublicType.rowTitleLarge)
                            wearerLine(wearer)
                        }
                        Spacer(minLength: 0)
                        Text("Open build").publicText(PublicTextStyle(14, .semibold))
                        Image(systemName: "chevron.right").publicText(CodexStyle.muted)
                    }
                    .frame(minHeight: 60)
                    .contentShape(.rect)
                }
                .buttonStyle(AgentsPressStyle(haptic: onWearer == nil ? PublicHaptics.selection : nil))
                .accessibilityIdentifier("driveDisc.build.\(wearer.id.rawValue)")
                if wearer.id != board.wearers.last?.id { EndgameHairline() }
            }
        }
    }

    private func wearerLine(_ wearer: DriveDiscInspectBoard.Wearer) -> some View {
        let slots = wearer.slots.map { String($0.rawValue) }.joined(separator: " ")
        let entry = station.agentsBoard.agent(wearer.id)
        let grade = entry?.tier?.rawValue
        let parts = ["\(wearer.pieces)pc", slots.isEmpty ? nil : "slots \(slots)", grade != nil ? nil : wearer.level.map { "Lv \($0)" },
                grade == nil ? wearer.mindscape.map { "M\($0)" } : nil].compactMap(\.self).joined(separator: " · ")
        return HStack(spacing: 6) {
            Text(parts).publicText(CodexStyle.detail)
            if let support = entry?.support {
                SupportMark(complete: support.complete, size: 12)
            } else if let grade {
                GradeLetters(text: grade, size: 12)
            }
        }
    }

}

private struct DiscPartitionCard: View {
    let flavor: WikiLore?
    let partitions: [DriveDiscCodexEntry.Partition]
    @State private var expanded = false
    @Environment(\.stationSheetSurface) private var surface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("FLAVOUR").publicText(CodexSheetStyle.kicker)
                Spacer()
                if !partitions.isEmpty {
                    Text("\(partitions.count) \(partitions.count == 1 ? "PARTITION" : "PARTITIONS")")
                        .publicText(CodexSheetStyle.kicker, color: PublicColor.faint)
                }
            }
            if let flavor {
                Text(flavor.pullQuote.text)
                    .publicText(PublicTextStyle(17, .semibold, tracking: -0.01))
                    .lineSpacing(3)
            }
            if !partitions.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    EndgameHairline()
                    Button {
                        withAnimation(PublicMotion.unlessReduced(PublicMotion.drawerSettle.speed(0.6), reduceMotion)) {
                            expanded.toggle()
                        }
                    } label: {
                        HStack {
                            Text(expanded ? "Hide partitions" : "See partitions")
                                .publicText(PublicType.rowTitle, color: PublicColor.figureDim)
                            Spacer()
                            StationDisclosure(expanded: expanded).foregroundStyle(PublicColor.figureDim)
                        }
                        .frame(minHeight: PublicMetric.tap)
                        .contentShape(.rect)
                    }
                    .buttonStyle(AgentsPressStyle())
                    .sensoryFeedback(PublicHaptics.selection, trigger: expanded)
                    .accessibilityIdentifier("driveDisc.partitions")

                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(Array(partitions.enumerated()), id: \.offset) { _, verse in partition(verse) }
                    }
                    .padding(.top, 6)
                    .padding(.bottom, 10)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(height: expanded ? nil : 0, alignment: .top)
                    .clipped()
                    .opacity(expanded ? 1 : 0)
                    .accessibilityHidden(!expanded)
                }
            }
        }
        .padding([.horizontal, .top], 16)
        .padding(.bottom, partitions.isEmpty ? 16 : 6)
        .background {
            PublicMorphSurface(CodexSheetStyle.discCard(radius: CodexSheetStyle.cardRadius).resolved(for: surface))
        }
    }

    private func partition(_ verse: DriveDiscCodexEntry.Partition) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verse.title.uppercased()).publicText(PublicTextStyle(9, tracking: 0.1, color: PublicColor.faint))
            CodexProse(paragraphs: verse.text.paragraphs, style: PublicTextStyle(15, color: PublicColor.detail))
        }
    }
}
