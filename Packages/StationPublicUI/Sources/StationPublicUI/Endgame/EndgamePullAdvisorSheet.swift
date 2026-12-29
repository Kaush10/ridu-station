import StationCore
import StationDesignKit
import SwiftUI

struct EndgamePullAdvisorSheet: View {
    let onLink: (PublicSheetRoute) -> Void

    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var board: PullAdvisorBoard?
    @State private var scope: PullAdvisorScope = .topImpact
    @State private var expanded: Set<Int> = []
    @State private var unfolded: Set<PullRecommendation.Lift> = []

    static let folded = 6

    var body: some View {
        let context = PullAdvisorContext(inputs: station.inputs)
        let prompt = PullAdvisorBoard.prompt(for: context)
        let resolved = prompt ?? station.cachedPullAdvisor(for: context) ?? board
        StationDrawer(prompt == nil ? .workspace : .fitted, spacing: 18) {
            StationDrawerHeader("Pull Advisor", subtitle: "Best unowned agent for your roster") {
                if case .advice(let advice) = resolved, !advice.candidates.isEmpty {
                    scopeMenu
                }
            }
            switch resolved {
            case nil:
                HStack(spacing: 8) {
                    PublicLoadingIndicator("Weighing every unowned agent")
                    Text("Weighing every unowned agent…")
                        .publicText(EndgameStyle.detail, color: PublicColor.muted)
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Weighing every unowned agent")
            case .guest:
                promptCard(title: "Link HoYoLAB to begin",
                           detail: "Scores unowned agents against your roster gaps and boss teams.",
                           linkTitle: "Link HoYoLAB")
            case .noAgents where station.inputs.isReading:
                promptCard(title: "Reading your roster…",
                           detail: "Scores unowned agents once HoYoLAB returns your roster.",
                           linkTitle: nil, reading: true)
            case .noAgents:
                let gap = EndgameSquadScanRosterGap.linked(station.inputs)
                promptCard(title: "No agents synced yet", detail: gap.detail ?? "", linkTitle: gap.keyTitle) {
                    switch gap {
                    case .signIn: onLink(.accountPage(.signIn))
                    case .verify, .chroniclePrivate: onLink(.accountPage(.verify))
                    case .refreshHoYoLAB: Task { await station.retryReads() }
                    case .reading, .refreshShowcase: break
                    }
                }
            case .advice(let advice):
                adviceContent(advice)
            }
        }
        .task(id: context) {
            if let cached = station.cachedPullAdvisor(for: context) {
                board = cached
                return
            }
            let result = await PullAdvisorBoard.load(context)
            guard !Task.isCancelled else { return }
            station.cachePullAdvisor(result, for: context)
            board = result
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: expanded)
        .sensoryFeedback(PublicHaptics.selection, trigger: unfolded)
        .accessibilityIdentifier("endgame.pullAdvisor.sheet")
    }

    private var scopeMenu: some View {
        Menu {
            Picker("Show", selection: $scope) {
                ForEach(PullAdvisorScope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(scope.title)
                    .publicText(EndgameStyle.scanMenuCompact)
                    .lineLimit(1)
                    .fixedSize()
                Image(systemName: "chevron.up.chevron.down")
                    .fixedPublicFont(.symbol(10.5, .semibold))
                    .foregroundStyle(PublicColor.detail)
            }
            .frame(minHeight: PublicMetric.tap)
            .publicHitOutset(horizontal: 8, vertical: 0)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(PublicHaptics.segment, trigger: scope)
        .accessibilityLabel("Show")
        .accessibilityValue(scope.title)
        .accessibilityIdentifier("endgame.pullAdvisor.scopeMenu")
    }

    @ViewBuilder private func adviceContent(_ advice: PullAdvisorAdvice) -> some View {
        EndgamePullAdvisorCoverageCard(coverage: advice.coverage)
        let sections = advice.sections(scope)
        if sections.isEmpty, !advice.candidates.isEmpty {
            Button {
                scope = .allUnowned
            } label: {
                HStack {
                    Text("Browse all \(advice.candidates.count) unowned agents")
                        .publicText(EndgameStyle.scanMenuCompact)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").publicText(EndgameStyle.chevron)
                }
                .padding(.horizontal, 4)
                .frame(minHeight: PublicMetric.tap)
                .contentShape(.rect)
            }
            .buttonStyle(EndgamePressStyle())
            .accessibilityIdentifier("endgame.pullAdvisor.browseAll")
        }
        ForEach(sections) { section in
            sectionView(section)
        }
    }

    private func sectionView(_ section: PullAdvisorSection) -> some View {
        let isUnfolded = unfolded.contains(section.lift)
        let shown = isUnfolded ? section.candidates : Array(section.candidates.prefix(Self.folded))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(section.title.uppercased())
                    .publicText(EndgameStyle.kicker)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text("\(section.candidates.count)")
                    .publicText(EndgameStyle.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, candidate in
                    if index > 0 {
                        StationHairline(leading: 70)
                    }
                    EndgamePullAdvisorRow(candidate: candidate, isExpanded: expanded.contains(candidate.id)) {
                        withAnimation(PublicMotion.unlessReduced(PublicMotion.reveal, reduceMotion)) {
                            expanded.formSymmetricDifference([candidate.id])
                        }
                    }
                }
                if shown.count < section.candidates.count {
                    StationHairline(leading: 14)
                    Button {
                        withAnimation(PublicMotion.unlessReduced(PublicMotion.reveal, reduceMotion)) {
                            _ = unfolded.insert(section.lift)
                        }
                    } label: {
                        HStack {
                            Text("\(section.candidates.count - shown.count) more")
                                .publicText(EndgameStyle.detail)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.down").publicText(EndgameStyle.chevron)
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: PublicMetric.tap)
                        .contentShape(.rect)
                    }
                    .buttonStyle(EndgamePressStyle())
                    .accessibilityLabel("Show \(section.candidates.count - shown.count) more")
                }
            }
            .publicSurface(.drawerGroup())
        }
        .accessibilityIdentifier("endgame.pullAdvisor.section.\(section.lift.rawValue)")
    }

    private func promptCard(title: String, detail: String, linkTitle: String?, reading: Bool = false,
                            action: (() -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    if reading { PublicLoadingIndicator(title).accessibilityHidden(true) }
                    Text(title).publicText(EndgameStyle.rowTitle)
                }
                Text(detail)
                    .publicText(EndgameStyle.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            if let linkTitle {
                MetalKey(linkTitle, fillsWidth: true, action: action ?? { onLink(.account) })
                    .accessibilityIdentifier("endgame.pullAdvisor.link")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.drawerGroup())
        .accessibilityIdentifier("endgame.pullAdvisor.prompt")
    }
}

private struct EndgamePullAdvisorCoverageCard: View {
    let coverage: PullAdvisorCoverage

    static let shownGaps = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("ROSTER COVERAGE").publicText(EndgameStyle.kicker)
                Spacer(minLength: 8)
                Text(coverage.ownedLine).publicText(EndgameStyle.muted)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(coverage.headline)
                    .publicText(EndgameStyle.scanEntryTitle)
                    .fixedSize(horizontal: false, vertical: true)
                Text(coverage.detail)
                    .publicText(EndgameStyle.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !coverage.missing.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Still missing").publicText(EndgameStyle.detail, color: PublicColor.muted)
                    PublicFlowLayout(spacing: 6) {
                        ForEach(coverage.missing.prefix(Self.shownGaps), id: \.self) { EndgamePullAdvisorTag(title: $0) }
                        if coverage.missing.count > Self.shownGaps {
                            Text("+\(coverage.missing.count - Self.shownGaps) more")
                                .publicText(EndgameStyle.tag, color: PublicColor.muted)
                                .padding(.vertical, 3)
                        }
                    }
                }
            }
            if let line = coverage.matchupLine {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "shield.lefthalf.filled")
                        .fixedPublicFont(.symbol(12, .semibold))
                        .foregroundStyle(PublicColor.glassDetail)
                    Text(line)
                        .publicText(EndgameStyle.detail, color: PublicColor.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.drawerGroup())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("endgame.pullAdvisor.coverage")
    }
}

private struct EndgamePullAdvisorRow: View {
    let candidate: PullAdvisorCandidate
    let isExpanded: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            EndgameFaceChip(face: candidate.face, size: 44, radius: PublicRadius.well)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(candidate.face.name)
                            .publicText(EndgameStyle.rowTitle)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        if let rarity = candidate.face.rarity {
                            Text("\(rarity.rawValue)-RANK").publicText(EndgameStyle.kicker)
                        }
                    }
                    HStack(spacing: 5) {
                        if let attribute = candidate.face.attribute {
                            EndgameAttributeGlyph(attribute: attribute, size: 12)
                        }
                        Text(candidate.kindLine).publicText(EndgameStyle.detail)
                    }
                    Text(candidate.rationale)
                        .publicText(EndgameStyle.detail, color: PublicColor.glassDetail)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(candidate.accessibilityLabel)

                if !candidate.moreGapTags.isEmpty {
                    PublicFlowLayout(spacing: 6) {
                        ForEach(candidate.moreGapTags, id: \.self) { EndgamePullAdvisorTag(title: $0) }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Also fills \(candidate.moreGapTags.joined(separator: ", "))")
                }

                if let line = candidate.matchupLine {
                    matchups(line)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(EdgeInsets(top: 14, leading: 14, bottom: candidate.matchupLine == nil ? 14 : 10, trailing: 14))
        .accessibilityIdentifier("endgame.pullAdvisor.row.\(candidate.id)")
    }

    @ViewBuilder private func matchups(_ line: String) -> some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Text(line)
                    .publicText(EndgameStyle.detail, color: PublicColor.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                StationDisclosure(expanded: isExpanded)
                    .publicText(EndgameStyle.chevron)
            }
            .frame(minHeight: 28)
            .publicHitOutset(vertical: 8)
        }
        .buttonStyle(EndgamePressStyle())
        .accessibilityLabel(line)
        .accessibilityValue(isExpanded ? "Showing bosses" : "")
        .accessibilityHint(isExpanded ? "Hides the boss names" : "Shows the boss names")
        .accessibilityIdentifier("endgame.pullAdvisor.matchups.\(candidate.id)")

        if isExpanded {
            VStack(alignment: .leading, spacing: 10) {
                if !candidate.openedBosses.isEmpty {
                    bossGroup("NEW FULL TEAMS", candidate.openedBosses)
                }
                if !candidate.improvedBosses.isEmpty {
                    bossGroup("HIGHER GRADES", candidate.improvedBosses)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .publicSurface(.well())
            .padding(.bottom, 4)
            .transition(.opacity)
        }
    }

    private func bossGroup(_ title: String, _ bosses: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).publicText(EndgameStyle.kicker)
            PublicFlowLayout(spacing: 6) {
                ForEach(bosses, id: \.self) { EndgamePullAdvisorTag(title: $0) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title.capitalized), \(bosses.joined(separator: ", "))")
    }
}

private struct EndgamePullAdvisorTag: View {
    let title: String

    var body: some View {
        Text(title)
            .publicText(EndgameStyle.tag)
            .lineLimit(1)
            .padding(EdgeInsets(top: 3, leading: 7, bottom: 3, trailing: 7))
            .background(EndgameStyle.tagGround, in: .rect(cornerRadius: EndgameStyle.scanChipRadius))
    }
}
