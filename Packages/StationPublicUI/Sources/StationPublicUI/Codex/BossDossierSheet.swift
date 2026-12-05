import StationCore
import StationDesignKit
import SwiftUI

struct BossDossierSheet: View {
    let bossName: String
    let cycleId: String?
    let root: PublicRoot
    @State private var tab: BossDossierTab
    @State private var phaseIndex = 0
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(bossName: String, cycleId: String? = nil, initialTab: BossDossierTab = .thisCycle, root: PublicRoot) {
        self.bossName = bossName
        self.cycleId = cycleId
        self.root = root
        self._tab = State(initialValue: initialTab)
    }

    var body: some View {
        let inputs = station.inputs
        let format = EndgameFormat(region: inputs.region)
        let board = BossDossierBoard(inputs, bossName: bossName, cycleId: cycleId)

        CompanionSheet(board.bossName, offlineSavedAt: board.offlineSavedAt, timeZone: inputs.region.timeZone) {
            BossDossierHero(board: board, showsSignals: board.showsHeroSignalStrip(on: tab))

            Picker("Section", selection: $tab) {
                ForEach(BossDossierTab.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("bossDossier.tabs")
            .sensoryFeedback(PublicHaptics.segment, trigger: tab)

            switch tab {
            case .thisCycle:
                BossDossierThisCycleTab(board: board, format: format) { cycleID in
                    navigation.present(.stageBuffs(cycleId: cycleID), on: root)
                } switchToIntel: {
                    withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) {
                        tab = .bossIntel
                    }
                }
            case .bossIntel:
                BossDossierIntelTab(board: board, phaseIndex: $phaseIndex)
            case .yourRuns:
                BossDossierRunsTab(board: board, format: format) {
                    withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) {
                        tab = .thisCycle
                    }
                }
            }
        }
        .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: tab)
        .task(id: bossName) {
            await station.loadBossIntel(named: bossName)
            if station.inputs.companion.currentAssaultBrief == nil {
                await station.loadAssaultBriefs()
            }
        }
    }
}

private struct BossDossierHero: View {
    let board: BossDossierBoard
    let showsSignals: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: showsSignals ? 12 : 0) {
            ZStack(alignment: .bottomLeading) {
                EndgameArt(url: board.art, name: board.bossName,
                           tint: board.weaknesses.first?.tint ?? PublicColor.muted,
                           focus: UnitPoint(x: 0.5, y: 0.25), radius: PublicRadius.tile, depth: .hero,
                           initials: EndgameStyle.bossInitials)
                    .frame(height: showsSignals ? 172 : 184)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .bottom) {
                        LinearGradient(colors: [.clear, PublicColor.heroShadow.opacity(0.85)],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: 92)
                            .clipShape(.rect(cornerRadius: PublicRadius.tile))
                    }

                VStack(alignment: .leading, spacing: 4) {
                    if showsSignals, board.stageBrief?.mode == .adversity {
                        CodexAdversityBadge()
                    }
                    Text(board.bossName)
                        .publicText(CodexStyle.heroTitle)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if showsSignals, let level = board.stageBrief?.enemyLevel {
                        Text("Lv \(level) · \(board.stageBrief?.mode == .adversity ? "Adversity Mode" : "Trial Mode")")
                            .publicText(CodexStyle.muted, color: PublicColor.figureDim)
                    }
                }
                .padding(14)
            }

            if showsSignals {
                PublicFlowLayout(spacing: 6, lineSpacing: 6) {
                    if board.allResZero {
                        CodexAllResZeroPill()
                    } else {
                        ForEach(board.weaknesses, id: \.self) { attribute in
                            CodexAttributePill(attribute: attribute, role: .weak)
                        }
                        ForEach(board.resistances, id: \.self) { attribute in
                            CodexAttributePill(attribute: attribute, role: .resist)
                        }
                    }
                    if let duration = board.primaryStun.duration {
                        let mult = board.primaryStun.multiplier.map { " · \(CodexFormat.stunMultiplier($0))" } ?? ""
                        CodexBadgeChip(label: "Stun \(CodexFormat.stunDuration(duration))\(mult)")
                    }
                    if let specialty = board.stageBrief?.suggestedSpecialty {
                        CodexBadgeChip(label: "Rec · \(specialty.rawValue)")
                    }
                }
                .accessibilityIdentifier("bossDossier.hero.signals")
            }
        }
        .padding(12)
        .publicSurface(.slab())
        .accessibilityIdentifier(showsSignals ? "bossDossier.hero.withSignals" : "bossDossier.hero.artOnly")
    }
}

private struct BossDossierThisCycleTab: View {
    let board: BossDossierBoard
    let format: EndgameFormat
    let openBuffs: (String?) -> Void
    let switchToIntel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let stage = board.stageBrief {
                let signalParts = [
                    stage.mode == .adversity ? "Adversity" : "Trial",
                    "Lv \(stage.enemyLevel)",
                    stage.suggestedSpecialty.map { "Suggested \($0.rawValue)" },
                ].compactMap { $0 }.joined(separator: " · ")

                StructuredMechanicCard(
                    kicker: "Stage mechanic",
                    title: stage.mode == .adversity ? "Adversity Stage Rule" : "Stage Rule",
                    signalText: signalParts,
                    mechanic: stage.stageMechanic
                )

                if !stage.performanceRule.text.isEmpty || !stage.targetScores.isEmpty {
                    PerformancePointsCard(stage: stage)
                }

                if let cycle = board.cycleBrief, !cycle.selectableBuffs.isEmpty {
                    CycleBuffsPreviewCard(cycle: cycle, format: format) {
                        openBuffs(cycle.cycleId)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("NOT IN CURRENT CYCLE").publicText(CodexStyle.kicker)
                    Text("No active Deadly Assault stage brief is listed for \(board.bossName).")
                        .publicText(CodexStyle.detail)
                        .fixedSize(horizontal: false, vertical: true)
                    MetalKey("View Boss Intel", compact: true, action: switchToIntel)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .publicSurface(.slab())
            }
        }
    }
}

private struct PerformancePointsCard: View {
    let stage: DeadlyAssaultStageBrief
    @State private var showsExact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("PERFORMANCE POINTS").publicText(CodexStyle.kicker)
                Spacer(minLength: 8)
                if let badge = performanceBadge {
                    CodexBadgeChip(label: badge, color: PublicColor.up)
                }
            }

            if !stage.performanceRule.text.isEmpty {
                switch stage.performanceRule.summary {
                case .triggerAndPayoff(let trigger, let payoff):
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top, spacing: 8) {
                            Text("TRIGGER")
                                .publicText(CodexStyle.kicker, color: PublicColor.amber)
                                .frame(width: 58, alignment: .leading)
                                .padding(.top, 2)
                            Text(trigger).publicText(CodexStyle.bodyStrong).fixedSize(horizontal: false, vertical: true)
                        }
                        HStack(alignment: .top, spacing: 8) {
                            Text("PAYOFF")
                                .publicText(CodexStyle.kicker, color: PublicColor.up)
                                .frame(width: 58, alignment: .leading)
                                .padding(.top, 2)
                            Text(payoff).publicText(CodexStyle.body).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { CodexStyle.searchWell.equatable() }
                case .body:
                    StructuredMechanicVerbatim(mechanic: stage.performanceRule, maxParagraphs: 1)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background { CodexStyle.searchWell.equatable() }
                }

                Button {
                    withAnimation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion)) {
                        showsExact.toggle()
                    }
                } label: {
                    HStack {
                        Text("Exact wording").publicText(CodexStyle.detail, color: PublicColor.figureDim)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .publicText(CodexStyle.muted)
                            .rotationEffect(.degrees(showsExact ? 90 : 0))
                    }
                    .frame(minHeight: 28)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)

                if showsExact {
                    StructuredMechanicVerbatim(mechanic: stage.performanceRule)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background { CodexStyle.searchWell.equatable() }
                }
            }

            if !stage.targetScores.isEmpty {
                EndgameHairline()
                HStack(spacing: 8) {
                    ForEach(Array(stage.targetScores.enumerated()), id: \.offset) { index, score in
                        VStack(alignment: .leading, spacing: 4) {
                            EndgameStars(lit: index + 1, size: 10, spacing: 2)
                            Text(EndgameFormat.number(score)).publicText(CodexStyle.statSmall)
                        }
                        .padding(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background { CodexStyle.searchWell.equatable() }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
    }

    private var performanceBadge: String? {
        let text = stage.performanceRule.text
        if let match = text.firstMatch(of: /(?i)([0-9][0-9,]*)\s+Performance\s+(?:Points|Score)/) {
            return "+\(match.1) pts"
        }
        if let cap = stage.targetScores.last {
            return "3★ \(EndgameFormat.number(cap))"
        }
        return nil
    }
}

private struct CycleBuffsPreviewCard: View {
    let cycle: DeadlyAssaultCycleBrief
    let format: EndgameFormat
    let openBuffs: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("CYCLE BUFFS").publicText(CodexStyle.kicker)
                    Text(format.range(cycle.startsAt, cycle.endsAt)).publicText(CodexStyle.muted)
                }
                Spacer(minLength: 8)
                MetalKey("Inspect all", compact: true, action: openBuffs)
            }

            VStack(spacing: 8) {
                ForEach(Array(cycle.selectableBuffs.enumerated()), id: \.offset) { _, buff in
                    HStack(alignment: .top, spacing: 10) {
                        ZStack {
                            Text(String(buff.name.prefix(1))).publicText(EndgameStyle.buffInitial)
                            PublicRemoteImage(buff.iconURL, fit: true)
                        }
                        .frame(width: 24, height: 24)
                        .padding(4)
                        .publicSurface(.well(radius: PublicRadius.lcd))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(buff.name).publicText(EndgameStyle.buffTitle)
                            if !buff.description.text.isEmpty {
                                Text(buff.description.text).publicText(CodexStyle.muted).lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(10)
                    .background { CodexStyle.searchWell.equatable() }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
    }
}

private struct BossDossierIntelTab: View {
    let board: BossDossierBoard
    @Binding var phaseIndex: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            let phases = board.phases
            let clamped = phases.indices.contains(phaseIndex) ? phaseIndex : 0
            let phase = phases.indices.contains(clamped) ? phases[clamped] : nil

            BossSpecPlate(board: board, phases: phases, phaseIndex: $phaseIndex, activePhase: phase)

            BossResistanceMatrixCard(rows: board.resistanceRows(phaseIndex: clamped), allResZero: board.allResZero)

            BossStunWindowCard(duration: phase?.stunDuration, multiplier: phase?.stunMultiplier)

            if let intel = board.intel {
                let primaryMechanic = intel.combatOverview ?? intel.overview
                if !primaryMechanic.text.isEmpty {
                    let meta = [intel.tier, intel.type, intel.faction].compactMap { $0 }.joined(separator: " · ")
                    StructuredMechanicCard(
                        kicker: "Battle overview",
                        title: intel.combatOverview != nil ? "Combat Intel" : "Overview",
                        signalText: meta.isEmpty ? nil : meta,
                        mechanic: primaryMechanic
                    )
                }
                if intel.combatOverview != nil, !intel.overview.text.isEmpty, intel.overview != intel.combatOverview {
                    StructuredMechanicCard(
                        kicker: "Field notes",
                        title: "Dossier Entry",
                        mechanic: intel.overview
                    )
                }
            } else if board.isLoadingIntel {
                HStack(spacing: 10) {
                    ProgressView().tint(PublicColor.detail)
                    Text("Loading boss intel...").publicText(CodexStyle.detail)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .publicSurface(.slab())
            }
        }
    }
}

private struct BossSpecPlate: View {
    let board: BossDossierBoard
    let phases: [BossPhaseStats]
    @Binding var phaseIndex: Int
    let activePhase: BossPhaseStats?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("SPEC PLATE").publicText(CodexStyle.kicker)
                Spacer(minLength: 8)
                if let intel = board.intel {
                    let tags = [intel.tier, intel.type, intel.faction].compactMap { $0 }
                    if !tags.isEmpty {
                        Text(tags.joined(separator: " · ")).publicText(CodexStyle.muted).lineLimit(1)
                    }
                }
            }

            if phases.count > 1 {
                HStack(spacing: 6) {
                    ForEach(Array(phases.enumerated()), id: \.offset) { index, phase in
                        Button(phase.name ?? "Phase \(phase.phase)") {
                            phaseIndex = index
                        }
                        .buttonStyle(.publicKey(phaseIndex == index ? .lit : .metal, compact: true))
                    }
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                statCell("HP", activePhase?.hp)
                statCell("ATK", activePhase?.attack)
                statCell("DEF", activePhase?.defense)
                statCell("DAZE", activePhase?.daze)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
    }

    private func statCell(_ label: String, _ value: Int?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).publicText(CodexStyle.kicker)
            PublicFigure(value.map(EndgameFormat.number) ?? "–", style: CodexStyle.statFigure)
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { CodexStyle.searchWell.equatable() }
    }
}

private struct BossResistanceMatrixCard: View {
    let rows: [BossDossierBoard.ResistanceRow]
    let allResZero: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("RESISTANCE MATRIX").publicText(CodexStyle.kicker)
                Spacer(minLength: 8)
                if allResZero {
                    CodexAllResZeroPill()
                } else {
                    Text("\u{2212}40%  ·  0%  ·  +40%").publicText(CodexStyle.muted)
                }
            }

            VStack(spacing: 10) {
                ForEach(rows) { row in
                    BossResistanceFaderRow(row: row)
                }
            }
            .padding(12)
            .background { CodexStyle.searchWell.equatable() }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
    }
}

private struct BossResistanceFaderRow: View {
    let row: BossDossierBoard.ResistanceRow

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                if row.attribute != .wind {
                    EndgameAttributeGlyph(attribute: row.attribute, size: 12)
                }
                Text(row.attribute.rawValue)
                    .publicText(row.attribute == .wind ? CodexStyle.windPill : CodexStyle.chip,
                                color: row.attribute == .wind ? Attribute.wind.tint : PublicColor.figureDim)
                    .lineLimit(1)
            }
            .frame(width: 78, alignment: .leading)

            GeometryReader { box in
                let half = box.size.width / 2
                let extent = abs(row.clampedFraction) * half
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: PublicRadius.indicator)
                        .fill(PublicColor.lampOff)
                        .frame(height: 8)
                    if row.percent < 0 {
                        RoundedRectangle(cornerRadius: PublicRadius.indicator)
                            .fill(PublicColor.up)
                            .frame(width: max(4, extent), height: 8)
                            .offset(x: half - max(4, extent))
                    } else if row.percent > 0 {
                        RoundedRectangle(cornerRadius: PublicRadius.indicator)
                            .fill(PublicColor.down)
                            .frame(width: max(4, extent), height: 8)
                            .offset(x: half)
                    }
                    Rectangle()
                        .fill(PublicColor.figureDim)
                        .frame(width: 2, height: 14)
                        .offset(x: half - 1)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 16)

            Text(CodexFormat.percent(row.percent))
                .publicText(CodexStyle.resistanceValue,
                            color: row.percent < 0 ? PublicColor.up : row.percent > 0 ? PublicColor.down : PublicColor.muted)
                .frame(width: 44, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct BossStunWindowCard: View {
    let duration: TimeInterval?
    let multiplier: Double?

    var body: some View {
        let cells = 12
        let lit = duration.map { min(cells, max(1, Int(($0 / 20.0 * Double(cells)).rounded()))) } ?? 0
        let readout: String = switch (duration, multiplier) {
        case (let seconds?, let mult?):
            "STUN \(CodexFormat.stunDuration(seconds)) · \(CodexFormat.stunMultiplier(mult)) DMG"
        case (let seconds?, nil):
            "STUN \(CodexFormat.stunDuration(seconds))"
        case (nil, let mult?):
            "STUN DMG \(CodexFormat.stunMultiplier(mult))"
        case (nil, nil):
            "STUN WINDOW —"
        }

        VStack(alignment: .leading, spacing: 10) {
            Text("STUN WINDOW").publicText(CodexStyle.kicker)

            HStack {
                Text(readout)
                    .fixedPublicFont(.lcd(14, .semibold))
                    .tracking(1.1)
                    .foregroundStyle(duration != nil || multiplier != nil ? PublicColor.lcdInk : PublicColor.faint)
                    .publicGlow(duration != nil ? PublicColor.lcdGlow : .clear, radius: 3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background { CodexStyle.lcdWell.equatable() }

            HStack(spacing: 4) {
                ForEach(0..<cells, id: \.self) { index in
                    RoundedRectangle(cornerRadius: PublicRadius.indicator)
                        .fill(index < lit ? PublicColor.lampGreen : PublicColor.lampOff)
                        .frame(height: 7)
                }
            }
            .padding(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
            .background { CodexStyle.searchWell.equatable() }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
        .accessibilityElement(children: .combine)
    }
}

private struct BossDossierRunsTab: View {
    let board: BossDossierBoard
    let format: EndgameFormat
    let scoutThisCycle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if board.runs.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        Text("00,000")
                            .fixedPublicFont(.lcd(22, .semibold))
                            .tracking(1.4)
                            .foregroundStyle(PublicColor.faint)
                        Spacer(minLength: 8)
                        HStack(spacing: 4) {
                            ForEach(0..<3, id: \.self) { _ in
                                EndgameStarShape()
                                    .fill(PublicColor.lampOff)
                                    .frame(width: 14, height: 14)
                            }
                        }
                    }
                    .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
                    .background { CodexStyle.lcdWell.equatable() }
                    .accessibilityElement()
                    .accessibilityLabel("00,000 points, 0 of 3 stars")

                    Text("No recorded runs against \(board.bossName) yet.")
                        .publicText(CodexStyle.detail)
                        .fixedSize(horizontal: false, vertical: true)

                    LitKey("Scout This Cycle", fillsWidth: true, action: scoutThisCycle)
                        .accessibilityIdentifier("bossDossier.scoutThisCycle")
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .publicSurface(.slab())
            } else {
                ForEach(board.runs) { run in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(format.range(run.opens, run.closes)).publicText(CodexStyle.detail)
                            if run.isAdversity {
                                CodexAdversityBadge()
                            }
                            Spacer(minLength: 8)
                            EndgameStars(lit: run.stars, size: 12, spacing: 3)
                        }

                        HStack(alignment: .bottom) {
                            PublicFigure(EndgameFormat.number(run.score), style: EndgameStyle.bossFigure)
                            Spacer(minLength: 8)
                            ForEach(run.buffs.prefix(2), id: \.name) { buff in
                                CodexBadgeChip(label: buff.name)
                            }
                        }

                        if let lineup = run.lineup {
                            EndgameHairline()
                            EndgameTeamRow(lineup: lineup)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .publicSurface(.slab())
                }
            }
        }
    }
}
