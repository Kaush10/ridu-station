import StationCore
import StationDesignKit
import SwiftUI

struct EndgameScreen: View {
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var activeAfterglow: EndgameAfterglowPresentation?
    @State private var scanSpacePresented = false
    @State private var scanSpaceMounted = false
    @State private var scanProgress: CGFloat = 0
    @State private var scanEdgeDrag: CGFloat = 0
    @State private var scanSessionID = UUID()
    @State private var initialSavedScan: EndgameScanRecord?
    @State private var pullAdvisorPresented = false
    @State private var linkAfterDismiss: PublicSheetRoute?
    @State private var savedScansMemo = EndgameSavedScansMemo()

    var body: some View {
        let inputs = station.inputs
        let board = station.endgameBoard
        let format = EndgameFormat(region: inputs.region)
        let savedScans = savedScansMemo.value(inputs: inputs, board: board)
        let wordmark = BrushWordmark.Name.endgame

        GeometryReader { viewport in
            let width = max(1, viewport.size.width)
            EndgameScanLayers(width: width, reduceMotion: reduceMotion, progress: scanProgress,
                              drag: $scanEdgeDrag) { progress in
                PublicHead(detent: navigation.detentBinding(for: .endgame), lip: board.lip, readout: board.readout,
                           title: wordmark.title, recedeProgress: progress) {
                    BrushWordmark(wordmark)
                } medium: {
                    EndgameInstrument(board: board, format: format, region: inputs.region, expanded: false, present: present)
                        .equatable()
                        .publicHeadReadout(board.headStatus.map(PublicHeadReadout.endgame))
                } expanded: {
                    EndgameInstrument(board: board, format: format, region: inputs.region, expanded: true, present: present)
                        .equatable()
                } content: {
                    EndgameBody(board: board, format: format, region: inputs.region,
                                hasSelectableBuffs: !(inputs.companion.currentAssaultBrief?.selectableBuffs.isEmpty ?? true),
                                read: EndgameReadState(
                                    reading: board.isLinked ? inputs.isReading : inputs.companion.isLoadingCycle,
                                    offline: inputs.isOffline || inputs.companion.isOffline),
                                savedScans: savedScans, reduceMotion: reduceMotion, displayScale: displayScale,
                                present: present, presentCodex: presentCodex, openAfterglow: openAfterglow,
                                openSquadScan: { openScanSpace(savedRecord: nil, board: board) },
                                openSavedScan: { record in openScanSpace(savedRecord: record, board: board) },
                                openPullAdvisor: { pullAdvisorPresented = true })
                        .equatable()
                }
                .allowsHitTesting(!scanSpacePresented)
                .accessibilityHidden(scanSpacePresented)
            } scan: {
                if scanSpaceMounted {
                    EndgameSquadScanSpace(
                        inputs: inputs,
                        board: board,
                        format: format,
                        initialRecord: initialSavedScan,
                        onRecordScan: { [revision = station.accountRevision] record in
                            await station.recordEndgameScan(record, revision: revision)
                        },
                        onClose: { closeScanSpace() },
                        onEdgeDragChanged: { translation in
                            withAnimation(PublicMotion.takeOver) {
                                scanEdgeDrag = max(0, translation)
                            }
                        },
                        onEdgeDragEnded: { translation, velocity in
                            if translation / width >= SidebarMotion.commit || velocity >= SidebarMotion.flick {
                                closeScanSpace()
                            } else {
                                withAnimation(reduceMotion ? PublicMotion.headFade : PublicMotion.sidebarSnap) {
                                    scanEdgeDrag = 0
                                }
                            }
                        }
                    )
                    .id(scanSessionID)
                }
            }
        }
        #if os(iOS)
        .toolbarVisibility(scanSpacePresented ? .hidden : .visible, for: .navigationBar)
        #endif
        .stationShellEdgeSwipeBlocked(scanSpacePresented)
        .toolbar {
            if board.shareable != nil, !scanSpacePresented {
                StationDrawerItem {
                    Button("Share this cycle", systemImage: "square.and.arrow.up") { present(.share(nil)) }
                }
            }
        }
        .sheet(item: presentedSheet, onDismiss: linkIfRequested) { sheet in
            Group {
                switch sheet {
                case .publicRoute(let route):
                    switch route {
                    case .cycle(let ref): EndgameCycleSheet(ref: ref ?? board.shareable)
                    case .season(let mode): EndgameSeasonSheet(mode: mode ?? .shiyu)
                    case .teams(let mode): EndgameTeamsSheet(mode: mode ?? .assault)
                    case .share(let ref): EndgameShareSheet(ref: ref ?? board.shareable)
                    case .day, .event, .codes, .account, .accountPage, .build, .bangboo, .discDomains,
                         .shareBuild, .pulls:
                        EmptyView()
                    }
                case .companion(let route):
                    CodexPresentedSheet(route: route, root: .endgame)
                case .pullAdvisor:
                    EndgamePullAdvisorSheet { route in
                        linkAfterDismiss = route
                        pullAdvisorPresented = false
                    }
                case .afterglow(let payload):
                    #if DEBUG
                    EndgameAfterglowSheet(plan: payload.plan,
                                          format: format, mode: .live(onShare: { present(.share($0)) }),
                                          debugStage: payload.debugStage)
                    #else
                    EndgameAfterglowSheet(plan: payload.plan,
                                          format: format, mode: .live(onShare: { present(.share($0)) }))
                    #endif
                }
            }
            .gameDrawer()
        }
        .task {
            if station.inputs.companion.currentAssaultBrief == nil {
                await station.loadAssaultBriefs()
            }
            if station.inputs.remoteArt, station.inputs.companion.riduStroll == nil {
                await station.loadRiduStroll()
            }
        }
        .onChange(of: station.accountRevision) {
            scanSpaceMounted = false
            scanSpacePresented = false
            scanProgress = 0
            scanEdgeDrag = 0
            initialSavedScan = nil
        }
        .onAppear {
            applyDebugAfterglowIfNeeded(board: board)
            #if DEBUG
            if navigation.extras(of: .endgame)["pullAdvisor"] == "open" {
                pullAdvisorPresented = true
            }
            #endif
        }
        .onChange(of: inputs.archive.endgame) { _, _ in
            applyDebugAfterglowIfNeeded(board: station.endgameBoard)
        }
    }

    private var presentedSheet: Binding<EndgamePresentedSheet?> {
        Binding(
            get: {
                if let activeAfterglow {
                    return .afterglow(activeAfterglow)
                }
                if pullAdvisorPresented {
                    return .pullAdvisor
                }
                if let codex = navigation.codexSheet(of: .endgame) {
                    return .companion(codex)
                }
                if let route = navigation.sheet(of: .endgame), !route.isAccount {
                    return .publicRoute(route)
                }
                return nil
            },
            set: { next in
                switch next {
                case .afterglow(let payload):
                    activeAfterglow = payload
                case .pullAdvisor:
                    pullAdvisorPresented = true
                case .publicRoute(let route):
                    activeAfterglow = nil
                    navigation.present(route, on: .endgame)
                case .companion(let route):
                    activeAfterglow = nil
                    navigation.present(route, on: .endgame)
                case nil:
                    if activeAfterglow != nil {
                        activeAfterglow = nil
                    } else if pullAdvisorPresented {
                        pullAdvisorPresented = false
                    } else if navigation.codexSheet(of: .endgame) != nil {
                        navigation.present(nil as CodexSheetRoute?, on: .endgame)
                    } else if let route = navigation.sheet(of: .endgame), !route.isAccount {
                        navigation.present(nil as PublicSheetRoute?, on: .endgame)
                    }
                }
            }
        )
    }

    private func present(_ route: PublicSheetRoute) {
        navigation.present(route, on: .endgame)
    }

    private func linkIfRequested() {
        guard let route = linkAfterDismiss else { return }
        linkAfterDismiss = nil
        present(route)
    }

    private func presentCodex(_ route: CodexSheetRoute) {
        navigation.present(route, on: .endgame)
    }

    private func openAfterglow(_ plan: EndgameAfterglowPlan, initialBoss: String?) {
        activeAfterglow = EndgameAfterglowPresentation(plan: plan.starting(with: initialBoss))
    }

    private func openScanSpace(savedRecord: EndgameScanRecord?, board: EndgameBoard) {
        if navigation.detent(of: .endgame) != .compact {
            navigation.setDetent(.compact, of: .endgame)
        }
        let bossArtURLs = EndgameSquadScanPlanner.primaryBossCards(from: board).compactMap(\.art)
        if !bossArtURLs.isEmpty {
            let scopePixels = PublicImageCache.bucketedPixelSize(CGSize(width: 318, height: 318), scale: displayScale)
            let deckPixels = PublicImageCache.bucketedPixelSize(CGSize(width: 134, height: 190), scale: displayScale)
            Task.detached(priority: .userInitiated) {
                for url in bossArtURLs {
                    _ = await PublicImageCache.shared.image(for: url, maxPixelSize: scopePixels)
                    if deckPixels != scopePixels {
                        _ = await PublicImageCache.shared.image(for: url, maxPixelSize: deckPixels)
                    }
                }
            }
        }
        initialSavedScan = savedRecord
        scanSessionID = UUID()
        scanEdgeDrag = 0
        scanSpaceMounted = true
        scanSpacePresented = true
        let animation = reduceMotion ? PublicMotion.headFade : PublicMotion.sidebarSnap
        withAnimation(animation) {
            scanProgress = 1
        }
    }

    private func closeScanSpace() {
        scanSpacePresented = false
        let animation = reduceMotion ? PublicMotion.headFade : PublicMotion.sidebarSnap
        withAnimation(animation, completionCriteria: .removed) {
            scanProgress = 0
            scanEdgeDrag = 0
        } completion: {
            if !scanSpacePresented {
                scanSpaceMounted = false
                initialSavedScan = nil
            }
        }
    }

    private func applyDebugAfterglowIfNeeded(board: EndgameBoard) {
        #if DEBUG
        guard activeAfterglow == nil,
              let raw = navigation.extras(of: .endgame)["afterglow"],
              let debugStage = EndgameAfterglowDebugStage(rawValue: raw),
              case .live(let live) = board.assault,
              live.afterglow.hasPendingCeremony
        else { return }
        activeAfterglow = EndgameAfterglowPresentation(
            plan: live.afterglow,
            debugStage: debugStage
        )
        #endif
    }
}

struct EndgameScanLayers<Page: View, Scan: View>: View {
    let width: CGFloat
    let reduceMotion: Bool
    let progress: CGFloat
    @Binding var drag: CGFloat
    @ViewBuilder let page: (CGFloat) -> Page
    @ViewBuilder let scan: Scan

    var body: some View {
        let fraction = max(0, min(1, progress - drag / width))
        ZStack {
            page(fraction)
                .offset(x: reduceMotion ? 0 : -width * 0.30 * fraction)
                .opacity(reduceMotion ? (1 - fraction) : 1)
            scan
                .offset(x: reduceMotion ? 0 : width * (1 - fraction))
                .opacity(reduceMotion ? fraction : 1)
        }
    }
}

private struct EndgameAfterglowPresentation: Hashable, Identifiable {
    let plan: EndgameAfterglowPlan
    #if DEBUG
    var debugStage: EndgameAfterglowDebugStage?
    #endif

    var id: String {
        "afterglow:\(plan.cycleID):\(plan.beats.first?.id ?? "all")"
    }
}

private enum EndgamePresentedSheet: Hashable, Identifiable {
    case publicRoute(PublicSheetRoute)
    case companion(CodexSheetRoute)
    case afterglow(EndgameAfterglowPresentation)
    case pullAdvisor

    var id: String {
        switch self {
        case .publicRoute(let route): "public:\(route.id)"
        case .companion(let route): "companion:\(route.id)"
        case .afterglow(let payload): payload.id
        case .pullAdvisor: "pullAdvisor"
        }
    }
}

@MainActor private final class EndgameSavedScansMemo {
    private struct Key: Equatable {
        let cycleID: String
        let scans: [EndgameScanRecord]
    }

    private var memo = StationLiveMemo<Key, EndgameSquadScanSavedGroups>()

    func value(inputs: PublicInputs, board: EndgameBoard) -> EndgameSquadScanSavedGroups {
        let cycleID = EndgameSquadScanPlanner.currentCycleID(board: board, inputs: inputs)
        let key = Key(cycleID: cycleID, scans: inputs.savedScans)
        return memo.value(for: key) {
            EndgameSquadScanPlanner.savedGroups(inputs: inputs, board: board)
        }
    }
}
