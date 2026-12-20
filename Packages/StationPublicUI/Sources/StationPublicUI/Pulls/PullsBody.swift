import StationCore
import StationDesignKit
import SwiftUI

struct PullsBody: View {
    let board: PullsBoard
    let oddsUnavailable: Bool
    let preview: PullsBoard.Simulation?
    let present: (PullsSheet) -> Void
    let show: (PullsPanel) -> Void
    let retry: () -> Void
    @Environment(PublicStation.self) private var station
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft: (input: PullsBoard.Simulation, odds: PullsBoard.Odds?)?

    var body: some View {
        let minimumHeight: CGFloat = typeSize.publicStacks ? 720 : 600
        GeometryReader { proxy in
            let inset = min(22, max(12, (proxy.size.width - 336) / 2))
            // At large sizes each guarantee gets its own row above the step keys.
            let controlsHeight: CGFloat = typeSize.publicStacks ? 444 : 392
            let diameter = min(164, max(0, proxy.size.width - inset * 2 - 14) / 2,
                               max(122, (proxy.size.height - controlsHeight) * 0.54))
            VStack(spacing: 0) {
                header.padding(.horizontal, inset)
                display
                    .padding(.horizontal, inset)
                    .background(alignment: .bottom) { slot }
                PullsDials(dials: board.dials, diameter: diameter, edit: { show(.pity($0.channel)) },
                           step: { channel, step in Task { await station.stepPity(on: channel, by: step) } },
                           toggle: { channel in Task { await station.toggleGuarantee(on: channel) } })
                    .padding(.horizontal, max(10, inset - 2))
                    .padding(.bottom, 12)
                    .background {
                        LinearGradient(colors: [PublicColor.slabTop, PublicColor.recess],
                                       startPoint: .top, endPoint: .bottom)
                            .padding(.bottom, -60)
                            .overlay(alignment: .top) {
                                Rectangle().fill(PublicColor.white.opacity(0.24)).frame(height: 1)
                            }
                            .publicCastShadow(PublicColor.black.opacity(0.68), radius: 5, y: -3, shape: .rounded(0))
                    }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .containerRelativeFrame(.vertical) { height, _ in max(minimumHeight, height) }
        .sensoryFeedback(trigger: board.plans.active?.id) { _, id in
            id == nil ? nil : PublicHaptics.passOpen
        }
        .task(id: preview) {
            guard let preview, !preview.planner.activeGoals.isEmpty else { draft = nil; return }
            do { try await Task.sleep(for: .milliseconds(70)) } catch { return }
            let reports = await preview.run()
            guard !Task.isCancelled else { return }
            let context = PullsContext(station.inputs, engine: GachaProbabilityEngine())
            draft = (preview, reports.map {
                PullsBoard.Odds(context: context, budget: board.farming, current: $0.current,
                                future: $0.future, draft: preview.planner)
            })
        }
    }

    private var header: some View {
        let plan = board.plans.active
        return HStack(spacing: 8) {
            Button { show(.library) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(plan?.name ?? "No active plan")
                            .publicText(PublicTextStyle(27, .bold, tracking: -0.025, maxScale: 1.25))
                        if plan != nil {
                            Image(systemName: "chevron.down")
                                .fixedPublicFont(.symbol(14, .semibold))
                                .foregroundStyle(PublicColor.detail)
                        }
                    }
                    Text(plan.map { plan in
                        PullGoalSummary.compact(plan.goals) { station.inputs.catalog.agent($0)?.name ?? "Agent" }
                    } ?? "Balances and pity saved.")
                        .publicText(PullsStyle.detail)
                        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
            .accessibilityHint("Choose or manage plans")
            Button(plan == nil ? "Plans" : "Goals") {
                if let plan { present(.planEditor(.edit(plan.id))) } else { show(.library) }
            }
            .buttonStyle(.publicKey(.metal))
        }
        .frame(minHeight: 78)
    }

    private var slot: some View {
        UnevenRoundedRectangle(topLeadingRadius: PublicRadius.head, topTrailingRadius: PublicRadius.head)
            .fill(LinearGradient(colors: [PublicColor.slabTop, PublicColor.recess],
                                 startPoint: .top, endPoint: .bottom))
            .overlay {
                Capsule().fill(PublicColor.black).padding(.horizontal, 10).padding(.top, 14).padding(.bottom, -15)
            }
            .frame(height: 42)
            .allowsHitTesting(false)
    }

    private var display: some View {
        VStack(spacing: 0) {
            glass
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(PublicColor.lcdGlass, in: .rect(cornerRadius: PublicRadius.drawerTile))
                .overlay {
                    RoundedRectangle(cornerRadius: PublicRadius.drawerTile)
                        .strokeBorder(PublicColor.black.opacity(0.8), lineWidth: 1)
                }
            budget
        }
        .padding([.horizontal, .top], 9)
        .padding(.bottom, 28)
        .publicSurface(.slab())
        .padding(.bottom, -28)
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var glass: some View {
        let odds = preview == nil ? board.odds : (draft?.input == preview ? draft?.odds : nil)
        if board.plans.active == nil || board.simulation.planner.activeGoals.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "waveform.path.ecg").fixedPublicFont(.symbol(35, .light))
                    .foregroundStyle(PublicColor.lcdInk)
                Text("What are you saving for?").publicText(PullsStyle.sectionTitle)
                Text("Pick an agent now or later.").publicText(PullsStyle.detail)
                Button("New plan") { present(.planEditor(.new)) }
                    .buttonStyle(PullsStyle.sheetKey(.lit))
                    .frame(maxWidth: 222)
                if !board.plans.archived.isEmpty {
                    Button("View archive") { present(.archivedPlans) }
                        .publicText(PullsStyle.cardTitle, color: PublicColor.lcdInk)
                        .frame(minHeight: 44).buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                }
            }
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.8)
        } else if !board.wallet.isSet && preview == nil {
            message("How many pulls do you have?", detail: "Enter a total or your balances.",
                    action: "Set budget") { present(.wallet) }
        } else if let odds, !odds.goals.isEmpty {
            PullsProbabilityChart(board: board, draftOdds: preview == nil ? nil : odds,
                                  forecast: preview?.projectedBudget != preview?.currentBudget,
                                  breakdown: { show(.odds) })
        } else if preview == nil ? oddsUnavailable : draft?.input == preview {
            message("Odds unavailable", detail: "Goals and wallet stay saved.", action: "Try again", retry)
        } else {
            PublicLoadingIndicator("Calculating odds")
        }
    }

    private func message(_ title: String, detail: String, action: String, _ tap: @escaping () -> Void) -> some View {
        VStack(spacing: 12) {
            Text(title).publicText(PullsStyle.sectionTitle)
            Text(detail).publicText(PullsStyle.detail)
            Button(action, action: tap).buttonStyle(PullsStyle.sheetKey(.lit)).frame(maxWidth: 224)
        }
        .multilineTextAlignment(.center)
    }

    private var budget: some View {
        let wallet = board.wallet
        return Button { present(.wallet) } label: {
            HStack(spacing: 12) {
                if wallet.isSet {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(PullsFormat.number(wallet.now))
                            .publicText(PublicTextStyle(28, .bold, expanded: true, tabular: true, maxScale: 1.15),
                                        color: PullsStyle.dialAmber)
                            .publicRoll(number: Double(wallet.now))
                        Text("pulls").publicText(PullsStyle.detail, color: PullsStyle.dialAmber)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Budget").publicText(PullsStyle.cardTitle)
                    Text(wallet.isSet ? "\(PullsFormat.number(wallet.polychromes)) poly · \(wallet.encrypted) tapes" : "Not set")
                        .publicText(PullsStyle.detail)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up")
                    .fixedPublicFont(.symbol(17, .semibold))
                    .foregroundStyle(PublicColor.detail)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .lineLimit(1)
            .minimumScaleFactor(0.68)
            .frame(height: 61)
            .contentShape(.rect)
        }
        .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
        .simultaneousGesture(DragGesture(minimumDistance: 14).onEnded { drag in
            if drag.translation.height < -22 { present(.wallet) }
        })
        .accessibilityIdentifier("pulls.budget")
    }
}

struct PullsBanners: View {
    let board: PullsBoard

    var body: some View {
        if let onNow = board.onNow {
            PullsSectionHeader("Live Banners", meta: onNow.detail).publicText(PullsStyle.sectionMeta)
            PullsOnNow(onNow: onNow)
        }
        if let next = board.next {
            PullsSectionHeader(next.title, meta: next.detail).publicText(PullsStyle.sectionMeta)
            PullsNextBanners(next: next)
        }
        PullsBangbooBay(bangboo: board.bangboo)
    }
}

private struct PullsNextBanners: View {
    let next: PullsBoard.NextPhase
    @Environment(PublicStation.self) private var station

    var body: some View {
        PullsNextPhase(next: next) { target in Task { await station.addTarget(target) } }
    }
}
