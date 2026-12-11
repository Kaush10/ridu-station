import StationCore
import StationDesignKit
import SwiftUI

struct WEngineInspectSheet: View {
    let engineID: Int?
    let engineName: String
    let root: PublicRoot

    @State private var selection: WEngineRefinement?
    @State private var attempt = 0
    @State private var loaded = false
    @State private var failures = 0
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let inputs = station.inputs
        let board = WEngineInspectBoard(inputs, id: engineID, name: engineName)
        let owned = board.wearers.first.flatMap { WEngineRefinement(rawValue: $0.refinement) }
        let refinement = selection ?? owned ?? .r1
        let offline = inputs.isOffline || inputs.companion.isOffline
        let fixtureFailure = CodexDrawerFixture.matches("08.8c")
        let unavailable = fixtureFailure || (loaded && board.baseATK == nil && board.passives.isEmpty)

        StationDrawer(.heroPeek, spacing: 12, prefersFull: CodexDrawerFixture.opensFull) {
            VStack(alignment: .leading, spacing: 14) {
                if fixtureFailure {
                    CodexOfflinePill()
                } else if let savedAt = board.offlineSavedAt {
                    CodexOfflinePill(reference: CodexSheetStyle.savedReference(savedAt, region: inputs.region))
                } else if offline, unavailable {
                    CodexOfflinePill()
                }
                identity(board)
                if unavailable || (attempt > 0 && !loaded) {
                    unavailableStats(loading: !loaded, offline: fixtureFailure || offline)
                } else {
                    stats(board)
                }
                owner(board)
            }
            .stationHero()

            if let passive = board.passive(for: refinement), !CodexDrawerFixture.matches("08.8c") {
                passiveCard(board, passive: passive, refinement: refinement, owned: owned)
                    .id("passive")
            } else if board.isLoading {
                CodexLoadingRows().codexCard()
            }
            if let lore = board.lore, !CodexDrawerFixture.matches("08.8c") {
                CodexLoreBlock(title: "Story", pullQuote: lore.pullQuote.text, paragraphs: lore.body.paragraphs,
                               closingQuote: lore.closingQuote?.text, attribution: lore.attribution)
                    .id("story")
            }
            ForEach(board.wearers.dropFirst()) { wearer in
                wearerRow(wearer, isSignature: board.signatureAgentName == wearer.name)
            }
        }
        .presentationBackground { CodexSheetStyle.drawerGround }
        .task(id: CompanionReadKey(attempt: attempt, offline: inputs.isOffline)) {
            loaded = false
            await station.loadWEngine(id: engineID, name: engineName)
            guard !Task.isCancelled else { return }
            if attempt == 1, WEngineInspectBoard(station.inputs, id: engineID, name: engineName).passives.isEmpty {
                failures += 1
            }
            withAnimation(PublicMotion.headFade) { loaded = true }
        }
        .sensoryFeedback(PublicHaptics.failure, trigger: failures)
        .animation(PublicMotion.headFade, value: unavailable)
        .task(id: station.inputs.uid) {
            if station.inputs.uid != nil, station.inputs.roster?.builtAgents.isEmpty ?? true { await station.readAgents() }
        }
    }

    private func identity(_ board: WEngineInspectBoard) -> some View {
        HStack(spacing: 16) {
            WEngineDiscArt(engine: board.catalogEngine, fallback: board.icon, name: board.name)
            VStack(alignment: .leading, spacing: 8) {
                Text("W-ENGINE").publicText(PublicTextStyle(10, tracking: 0.12, color: PublicColor.muted))
                Text(board.name)
                    .publicText(CodexSheetStyle.title)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 10) {
                    if let rarity = board.rarity {
                        PublicRemoteImage(station.inputs.remoteArt ? CodexDrawerArt.rankCoin(rarity) : nil, fit: true) {
                            CodexRankStamp(rank: rarity)
                        }
                        .frame(width: 22, height: 22)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(rarity.rawValue.uppercased()) rank")
                    }
                    if let specialty = board.specialty {
                        HStack(spacing: 5) {
                            CodexAssetIcon(url: CodexArtwork.icon(for: specialty), fallback: "·", size: 18)
                            Text(specialty.rawValue)
                                .publicText(PublicTextStyle(14, color: PublicColor.figureDim))
                        }
                    }
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func unavailableStats(loading: Bool, offline: Bool) -> some View {
        HStack(spacing: 12) {
            if loading {
                ProgressView().controlSize(.small)
                Text("Loading W-Engine details…").publicText(CodexStyle.detail)
            } else {
                Text(offline ? "Offline · no saved W-Engine details" : "W-Engine details unavailable")
                    .publicText(CodexStyle.detail)
                Spacer(minLength: 0)
                MetalKey("Retry", compact: true) { attempt += 1 }
                    .accessibilityLabel("Retry loading W-Engine details")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
        .publicSurface(CodexSheetStyle.flat(PublicColor.lcdGlass, shape: .rounded(PublicRadius.drawerTile)))
    }

    private func stats(_ board: WEngineInspectBoard) -> some View {
        HStack(spacing: 0) {
            stat("BASE ATK", board.baseATK.map { EndgameFormat.number($0.upperBound) } ?? "–")
            PublicColor.hairline.frame(width: 1, height: 32)
            let secondary = board.secondaryStat
            let value = secondary.map {
                $0.values.upperBound.formatted(.number.precision(.fractionLength(0...1)).locale(CodexFormat.locale))
                    + ($0.isPercent ? "%" : "")
            } ?? "–"
            stat((secondary?.name ?? "SECONDARY").uppercased(), value)
            Text("AT LV 60").publicText(CodexSheetStyle.kicker).padding(.trailing, 16)
        }
        .frame(minHeight: 62)
        .publicSurface(CodexSheetStyle.flat(PublicColor.lcdGlass.opacity(0.72), shape: .rounded(PublicRadius.drawerTile)))
    }

    private func stat(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).publicText(PublicTextStyle(9, tracking: 0.1, color: PublicColor.muted))
            Text(value).publicText(PublicTextStyle(22, .heavy, tabular: true))
        }
        .padding(.leading, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func owner(_ board: WEngineInspectBoard) -> some View {
        if let wearer = board.wearers.first {
            wearerRow(wearer, isSignature: board.signatureAgentName == wearer.name)
        } else {
            HStack(spacing: 12) {
                face(board.signatureArt, name: board.signatureAgentName ?? "").opacity(0.45)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Not on your agents").publicText(PublicType.rowTitle)
                    if let name = board.signatureAgentName {
                        Text(board.signatureOnRoster ? "Signature · \(name)" : "Signature · \(name), not on your roster")
                            .publicText(CodexStyle.detail)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 2)
            .frame(minHeight: 52)
        }
    }

    private func wearerRow(_ wearer: WEngineInspectBoard.Wearer, isSignature: Bool) -> some View {
        Button {
            navigation.presentBuild(of: wearer.id, on: root)
        } label: {
            HStack(spacing: 12) {
                face(wearer.art, name: wearer.name)
                VStack(alignment: .leading, spacing: 2) {
                    Text("On \(wearer.name) · R\(wearer.refinement)").publicText(PublicType.rowTitle)
                    HStack(spacing: 6) {
                        if isSignature {
                            Text("Signature").publicText(PublicTextStyle(13, .semibold, color: PublicColor.amber))
                        }
                        HStack(spacing: 3) {
                            ForEach(1...5, id: \.self) { index in
                                RoundedRectangle(cornerRadius: PublicRadius.pip)
                                    .fill(index <= wearer.refinement
                                          ? (isSignature ? PublicColor.amber : PublicColor.a1Green)
                                          : PublicColor.white.opacity(0.14))
                                    .frame(width: 8, height: 4)
                            }
                        }
                        .accessibilityHidden(true)
                    }
                }
                Spacer(minLength: 4)
                Text("Build ›").publicText(PublicTextStyle(15, .semibold, color: PublicColor.figureDim))
            }
            .padding(.leading, 2)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("wEngine.build.\(wearer.id.rawValue)")
    }

    private func face(_ art: URL?, name: String) -> some View {
        CodexAssetIcon(url: art, fallback: String(name.prefix(1)), size: 40)
            .publicSurface(CodexSheetStyle.face)
            .clipShape(Circle())
    }

    private func passiveCard(_ board: WEngineInspectBoard, passive: WEngineCodexEntry.Passive,
                             refinement: WEngineRefinement, owned: WEngineRefinement?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("W-ENGINE PASSIVE").publicText(CodexSheetStyle.kicker)
            Text(board.passiveName ?? "W-Engine effect").publicText(CodexSheetStyle.cardTitle)
            refinementKeys(refinement, owned: owned)
            CodexProse(paragraphs: passive.mechanic.paragraphs, litVariables: true, rollValues: true)
            if !board.refinementRows.isEmpty { scalingTable(board.refinementRows, refinement: refinement) }
            if let flavor = board.flavor {
                VStack(alignment: .leading, spacing: 6) {
                    EndgameHairline()
                    Text("FLAVOUR").publicText(CodexSheetStyle.kicker, color: PublicColor.faint)
                    Text(flavor.pullQuote.text)
                        .publicText(PublicTextStyle(14, italic: true, color: PublicColor.detail))
                        .lineSpacing(3)
                }
                .padding(.top, 6)
            }
        }
        .codexCard()
    }

    private func refinementKeys(_ refinement: WEngineRefinement, owned: WEngineRefinement?) -> some View {
        HStack(spacing: 2) {
            ForEach(WEngineRefinement.allCases, id: \.self) { rank in
                Button {
                    withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) { selection = rank }
                } label: {
                    HStack(spacing: 5) {
                        Text("R\(rank.rawValue)")
                            .publicText(PublicTextStyle(12, refinement == rank ? .bold : .semibold,
                                                       color: refinement == rank ? PublicColor.text : PublicColor.muted))
                        if rank == owned {
                            PublicColor.lcdInk.clipShape(Circle()).frame(width: 5, height: 5)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .background(refinement == rank ? PublicColor.machined : .clear,
                                in: .rect(cornerRadius: PublicRadius.iconWell))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(refinement == rank ? .isSelected : [])
                .accessibilityValue(rank == owned ? "Yours" : "")
                .accessibilityIdentifier("wEngine.refinement.r\(rank.rawValue)")
            }
        }
        .padding(2)
        .publicSurface(CodexSheetStyle.flat(PublicColor.sidebarChamber, shape: .rounded(PublicRadius.lcd)))
        .sensoryFeedback(PublicHaptics.selection, trigger: selection)
    }

    private func scalingTable(_ rows: [WEngineCodexEntry.RefinementRow], refinement: WEngineRefinement) -> some View {
        let ranks = WEngineRefinement.allCases
        return VStack(spacing: 0) {
            tableRow("BY REFINEMENT", values: ranks.map { "R\($0.rawValue)" }, refinement: refinement, header: true)
            ForEach(rows, id: \.variable) { row in
                EndgameHairline()
                tableRow(row.label ?? "Value \(row.variable)", values: ranks.map { row.values[$0] ?? "–" },
                         refinement: refinement, header: false)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(alignment: .trailing) {
            Color.clear.publicSurface(CodexSheetStyle.flat(PublicColor.a1Green.opacity(0.08),
                                                           shape: .rounded(PublicRadius.iconWell)))
                .frame(width: 46)
                .padding(.vertical, 4)
                .padding(.trailing, 10 + CGFloat(5 - refinement.rawValue) * 46)
        }
        .publicSurface(CodexSheetStyle.flat(PublicColor.sidebarChamber, shape: .rounded(PublicRadius.instrument)))
    }

    private func tableRow(_ label: String, values: [String], refinement: WEngineRefinement, header: Bool) -> some View {
        HStack(spacing: 0) {
            Text(label)
                .publicText(header ? PublicTextStyle(9, tracking: 0.08, color: PublicColor.faint) : CodexStyle.detail)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                let picked = index + 1 == refinement.rawValue
                Text(value)
                    .publicText(PublicTextStyle(header ? 10 : 12, picked ? .bold : .regular, tabular: true,
                                               color: picked ? (header ? PublicColor.text : PublicColor.a1Green) : PublicColor.muted))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 46, alignment: .trailing)
            }
        }
        .frame(minHeight: header ? 26 : 34)
    }
}
