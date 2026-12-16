import StationCore
import StationDesignKit
import SwiftUI

struct WEngineInspectSheet: View {
    let engineID: Int?
    let engineName: String
    let root: PublicRoot
    var wearer: AgentID?
    var onWearer: ((AgentID) -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var refinementKey
    @State private var selection: WEngineRefinement?
    @State private var read = CodexRead()
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let inputs = station.inputs
        let board = WEngineInspectBoard(inputs, id: engineID, name: engineName, wearer: wearer)
        let owned = board.wearers.first.flatMap { WEngineRefinement(rawValue: $0.refinement) }
        let refinement = selection ?? owned ?? .r1
        let loading = read.loading || board.isLoading
        let unavailable = board.baseATK == nil && board.secondaryStat == nil && board.passives.isEmpty && (loading || read.failed)

        StationDrawer(.heroPeek, spacing: 12, prefersFull: CodexDrawerFixture.opensFull) {
            VStack(alignment: .leading, spacing: 14) {
                identity(board)
                if unavailable {
                    CodexStatusRow(subject: "W-Engine details", loading: loading) { read.retry() }
                } else {
                    stats(board)
                }
                owner(board)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: 326, alignment: .top)
            .stationHero()

            if let passive = board.passive(for: refinement) {
                passiveCard(board, passive: passive, refinement: refinement, owned: owned)
                    .id("passive")
            } else if loading {
                CodexLoadingRows().codexCard()
            } else if read.failed && !unavailable {
                CodexStatusRow(subject: "W-Engine passive") { read.retry() }
            }
            if let lore = board.lore {
                CodexLoreBlock(title: "Story", pullQuote: lore.pullQuote.text, paragraphs: lore.body.paragraphs,
                               closingQuote: lore.closingQuote?.text, attribution: lore.attribution)
                    .id("story")
            }
            ForEach(board.wearers.dropFirst()) { wearer in
                wearerRow(wearer, isSignature: board.signatureAgentName == wearer.name)
            }
        }
        .codexRead($read, resource: engineName, offline: inputs.isOffline) {
            await station.loadWEngine(id: engineID, name: engineName)
            let entry = station.inputs.companion.wEngine(id: engineID, name: engineName)
            return entry?.savedAt != nil || entry?.passives.isEmpty == false
        }
        .animation(PublicMotion.headFade, value: unavailable)
        .task(id: station.inputs.uid) {
            if station.inputs.uid != nil, station.inputs.roster?.builtAgents.isEmpty ?? true { await station.readAgents() }
        }
    }

    private func identity(_ board: WEngineInspectBoard) -> some View {
        let stacked = typeSize.publicStacks
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            WEngineDiscArt(engine: board.catalogEngine, fallback: board.icon, name: board.name, ringSize: stacked ? 120 : 176)
                .id(board.id)
            VStack(alignment: .leading, spacing: 8) {
                Text("W-ENGINE").publicText(PublicTextStyle(10, tracking: 0.12, color: PublicColor.muted))
                Text(board.name)
                    .publicText(PublicTextStyle(24, .heavy, expanded: true, tracking: -0.01))
                    .lineLimit(board.name.contains(" ") ? 3 : 1)
                    .minimumScaleFactor(0.58)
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
        .publicSurface(CodexSheetStyle.readout)
    }

    private func stat(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).publicText(PublicTextStyle(9, tracking: 0.1, color: PublicColor.muted))
            Text(value).publicText(PublicTextStyle(22, .heavy, expanded: true, tabular: true))
        }
        .padding(.leading, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func owner(_ board: WEngineInspectBoard) -> some View {
        if let wearer = board.wearers.first {
            wearerRow(wearer, isSignature: board.signatureAgentName == wearer.name)
        } else if station.inputs.readingEquipment {
            AgentReadingRow(label: "Reading equipped agents")
        } else if station.inputs.equipmentUnavailable {
            Text("Equipment unavailable").publicText(CodexStyle.detail).frame(minHeight: 52)
        } else {
            HStack(spacing: 12) {
                face(board.signatureArt, name: board.signatureAgentName ?? "").opacity(0.45)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Not on your agents").publicText(PublicType.rowTitle)
                    if let name = board.signatureAgentName {
                        Text(board.signatureOnRoster ? "Signature · \(name)" : "Signature · \(name), not owned")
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
            if let onWearer { onWearer(wearer.id) }
            else { navigation.presentBuild(of: wearer.id, on: root) }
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
        .buttonStyle(AgentsPressStyle(haptic: onWearer == nil ? PublicHaptics.selection : nil))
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
            CodexProse(paragraphs: passive.mechanic.paragraphs, litVariables: true, rollValues: true)
            refinementKeys(refinement, owned: owned)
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
                    guard rank != refinement else { return }
                    withAnimation(PublicMotion.reducedToFade(PublicMotion.passLatch, reduceMotion)) { selection = rank }
                } label: {
                    Text("R\(rank.rawValue)")
                        .publicText(PublicTextStyle(12, refinement == rank ? .bold : .semibold,
                                                   color: refinement == rank ? PublicColor.text : PublicColor.muted))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { CodexSelection(selected: refinement == rank, namespace: refinementKey) }
                        .contentShape(.rect)
                }
                .buttonStyle(AgentsPressStyle())
                .accessibilityAddTraits(refinement == rank ? .isSelected : [])
                .accessibilityValue(rank == owned ? "Yours" : "")
                .accessibilityIdentifier("wEngine.refinement.r\(rank.rawValue)")
            }
        }
        .padding(2)
        .publicSurface(.well(radius: PublicRadius.lcd))
        .sensoryFeedback(PublicHaptics.selection, trigger: selection)
    }
}
