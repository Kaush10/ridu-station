import StationCore
import StationDesignKit
import SwiftUI

struct BossCycleReadout: View {
    let board: BossDossierBoard

    var body: some View {
        if let stage = board.stageBrief {
            HStack(spacing: 6) {
                let mode = stage.mode == .adversity ? "ADVERSITY" : board.stageNumber.map { "TRIAL \($0)" } ?? "TRIAL"
                let suggested = stage.suggestedSpecialty
                Text("\(mode) · LV \(stage.enemyLevel)\(suggested == nil ? "" : " · REC")")
                    .publicText(CodexSheetStyle.kicker, color: PublicColor.detail)
                if let suggested {
                    CodexAssetIcon(url: CodexArtwork.icon(for: suggested), fallback: "·", size: 16)
                    Text(suggested.rawValue.uppercased()).publicText(CodexSheetStyle.kicker, color: PublicColor.detail)
                }
                Spacer(minLength: 4)
                if let run = board.bestRun {
                    EndgameStars(lit: run.stars, size: 12, spacing: 2)
                    Text(EndgameFormat.number(run.score)).publicText(PublicTextStyle(13, .bold, tabular: true))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
    }
}

struct BossCyclePanel: View {
    let board: BossDossierBoard
    let openBuffs: (String?) -> Void
    let showIntel: () -> Void

    @Environment(PublicStation.self) private var station

    var body: some View {
        let inputs = station.inputs
        switch board.cycleState {
        case .listed(let stage):
            BossCycleReadout(board: board)
            mechanic(stage.stageMechanic)
            if !stage.performanceRule.text.isEmpty || !stage.targetScores.isEmpty {
                performance(stage)
            }
            if let buffs = board.cycleBrief?.selectableBuffs, !buffs.isEmpty {
                buffRows(buffs)
            }
        case .outsideRotation:
            let dates = board.cycleBrief.map { EndgameFormat(region: inputs.region).range($0.startsAt, $0.endsAt) }
            BossDossierEmpty(kind: .cycle, title: "Outside this cycle",
                             message: "\(board.shortName) isn’t in the Deadly Assault lineup\(dates.map { " for " + $0 } ?? "").",
                             actionTitle: "View Boss Intel", action: showIntel)
        case .loading, .unavailable:
            if board.bossName.contains("???") {
                Text("Stage details are hidden until the boss is revealed.").publicText(CodexSheetStyle.prose)
            } else {
                CodexStatusRow(subject: "stage details", loading: board.cycleState == .loading,
                               offline: inputs.isOffline || inputs.companion.isOffline) {
                    Task { await station.loadAssaultBriefs() }
                }
                MetalKey("View Boss Intel", action: showIntel)
            }
        }
    }

    @ViewBuilder
    private func mechanic(_ rule: StructuredMechanic) -> some View {
        switch rule.summary {
        case .triggerAndPayoff(let trigger, let payoff):
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 0) {
                    Circle().fill(PublicColor.text).frame(width: 8, height: 8)
                    Rectangle().fill(PublicColor.glassHairline).frame(width: 1.5, height: 34)
                    Image(systemName: "arrow.down")
                        .publicText(PublicTextStyle(10, .semibold))
                }
                .frame(width: 10)
                .padding(.top, 6)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TRIGGER").publicText(CodexSheetStyle.kicker)
                        Text(trigger).publicText(PublicType.rowTitleLarge)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("PAYOFF").publicText(CodexSheetStyle.kicker)
                        Text(payoff).publicText(CodexSheetStyle.prose)
                    }
                }
            }
            .padding(.horizontal, 2)
        case .body:
            CodexProse(paragraphs: rule.paragraphs).padding(.horizontal, 2)
        }
    }

    private func performance(_ stage: DeadlyAssaultStageBrief) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("PERFORMANCE")
                .publicText(PublicTextStyle(10, .medium, tracking: 0.12, color: PublicColor.a1Green.opacity(0.56)))
            CodexProse(paragraphs: stage.performanceRule.paragraphs, style: PublicTextStyle(13, color: PublicColor.figureDim))
            HStack(spacing: 6) {
                ForEach(Array(stage.targetScores.enumerated()), id: \.offset) { index, target in
                    let lit = index < (board.bestRun?.stars ?? 0)
                    let ink = lit ? PublicColor.lcdInk : PublicColor.dimMetal
                    VStack(alignment: .leading, spacing: 3) {
                        Text(String(repeating: "★", count: index + 1)).publicText(PublicTextStyle(10, .semibold, color: ink))
                        Text(EndgameFormat.number(target)).publicText(PublicTextStyle(14, .semibold, tabular: true, color: ink))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(lit ? PublicColor.a1Green.opacity(0.08) : PublicColor.artGround,
                                in: .rect(cornerRadius: PublicRadius.iconWell))
                    .accessibilityLabel("\(index + 1) star target, \(target)")
                    .accessibilityAddTraits(lit ? .isSelected : [])
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 11)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.lcdReadout)
    }

    private func buffRows(_ buffs: [CycleBuff]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("CYCLE BUFFS · PICK 1 PER RUN").publicText(CodexSheetStyle.kicker)
                Spacer()
                Button("All \(buffs.count) ›") { openBuffs(nil) }
                    .frame(minHeight: 44)
                    .publicText(PublicTextStyle(13, .semibold, color: PublicColor.detail))
                    .buttonStyle(AgentsPressStyle())
            }
            ForEach(buffs, id: \.name) { buff in
                Button { openBuffs(buff.name) } label: {
                    HStack(spacing: 10) {
                        CodexAssetIcon(url: buff.iconURL, fallback: String(buff.name.prefix(1)), size: 20)
                        Text(buff.name).publicText(PublicTextStyle(14, .semibold))
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").publicText(CodexStyle.muted)
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(AgentsPressStyle())
                if buff.name != buffs.last?.name { EndgameHairline() }
            }
        }
        .padding(.horizontal, 2)
    }
}

struct BossIntelPanel: View {
    let board: BossDossierBoard
    @Binding var phaseIndex: Int
    @Namespace private var phaseKey
    let loading: Bool
    let offline: Bool
    let retry: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let phase = board.phases.indices.contains(phaseIndex) ? board.phases[phaseIndex] : board.phases.first
        if let phase {
            specs(phase)
        }
        if phase?.elementalResistances.isEmpty == false || !board.weaknesses.isEmpty || !board.resistances.isEmpty {
            resistances
        }
        if let intel = board.intel {
            let overview = intel.combatOverview ?? intel.overview
            if !overview.text.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Combat overview").publicText(CodexSheetStyle.cardTitle).accessibilityAddTraits(.isHeader)
                    CodexProse(paragraphs: overview.paragraphs)
                }
                .padding(.horizontal, 2)
            }
            if intel.combatOverview != nil, let notes = intel.fieldNotes {
                CodexLoreBlock(title: "Field Notes", pullQuote: notes.pullQuote.text, paragraphs: notes.body.paragraphs,
                               closingQuote: notes.closingQuote?.text, attribution: notes.attribution)
                    .id("boss.notes")
            }
        } else if board.bossName.contains("???") {
            Text("Intel is hidden until the boss is revealed.").publicText(CodexSheetStyle.prose)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("BATTLE OVERVIEW").publicText(CodexSheetStyle.kicker)
                CodexStatusRow(subject: "boss intel", loading: board.isLoadingIntel || loading, offline: offline, retry: retry)
                if !board.hasCatalogEntry {
                    Text("\(board.bossName) has no catalog entry yet, so only its name and stage brief show.")
                        .publicText(CodexStyle.detail)
                }
            }
            .codexCard(.drawerGroup(radius: CodexSheetStyle.cardRadius))
            .transition(.opacity)
            .animation(PublicMotion.headFade, value: board.isLoadingIntel)
        }
    }

    private func specs(_ phase: BossPhaseStats) -> some View {
        let hasBase = phase.hp != nil || phase.attack != nil || phase.defense != nil || phase.daze != nil
        let hasStun = phase.stunDuration != nil || phase.stunMultiplier != nil
        return VStack(alignment: .leading, spacing: 10) {
            if board.phases.count > 1 {
                HStack(spacing: 2) {
                    ForEach(Array(board.phases.enumerated()), id: \.offset) { index, item in
                        Button {
                            withAnimation(PublicMotion.reducedToFade(PublicMotion.passLatch, reduceMotion)) { phaseIndex = index }
                        } label: {
                            Text(item.name ?? "Phase \(item.phase)")
                                .publicText(PublicTextStyle(13, phaseIndex == index ? .bold : .semibold,
                                                           color: phaseIndex == index ? PublicColor.text : PublicColor.detail))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .padding(.horizontal, 4)
                                .background { CodexSelection(selected: phaseIndex == index, namespace: phaseKey) }
                                .contentShape(.rect)
                        }
                        .buttonStyle(AgentsPressStyle())
                        .accessibilityAddTraits(phaseIndex == index ? .isSelected : [])
                    }
                }
                .padding(2)
                .publicSurface(.instrumentWell(radius: PublicRadius.well))
                .sensoryFeedback(PublicHaptics.selection, trigger: phaseIndex)
            } else if hasBase {
                Text("BASE STATS").publicText(CodexSheetStyle.kicker)
            }
            if hasBase || hasStun {
                VStack(spacing: 12) {
                    if hasBase {
                        HStack(spacing: 0) {
                            stat("HP", phase.hp.map(EndgameFormat.number))
                            stat("ATK", phase.attack.map(EndgameFormat.number))
                            stat("DEF", phase.defense.map(EndgameFormat.number))
                            stat("DAZE", phase.daze.map(EndgameFormat.number))
                        }
                    }
                    if hasStun {
                        if hasBase { EndgameHairline() }
                        HStack(spacing: 0) {
                            if let duration = phase.stunDuration {
                                stat("STUN DURATION", CodexFormat.stunDuration(duration))
                            }
                            if let multiplier = phase.stunMultiplier {
                                stat("STUN DMG", CodexFormat.stunMultiplier(multiplier))
                            }
                        }
                        .id("boss.stun")
                    }
                }
                .padding(12)
                .publicSurface(.lcdReadout)
            }
        }
    }

    private func stat(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).publicText(PublicTextStyle(10, .medium, tracking: 0.1, color: PublicColor.a1Green.opacity(0.56)))
            Text(value ?? "–")
                .publicText(PublicTextStyle(15, .semibold, tabular: true,
                                           color: value == nil ? PublicColor.faint : PublicColor.lcdInk))
                .publicRoll(value)
                .publicGlow(PublicColor.lcdInk.opacity(value == nil ? 0 : 0.4), radius: 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .accessibilityElement(children: .combine)
    }

    private var resistances: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(board.phases.count > 1 ? "RESISTANCE · PHASE \(phaseIndex + 1)" : "RESISTANCE")
                    .publicText(CodexSheetStyle.kicker)
                Spacer()
                Text("−40 … +40").publicText(CodexSheetStyle.kicker)
            }
            .padding(.horizontal, 2)
            HStack(spacing: 0) {
                ForEach(board.resistanceRows(phaseIndex: phaseIndex)) { row in
                    BossResistanceChannel(row: row)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .publicSurface(.instrumentWell())
        }
    }
}

private struct BossResistanceChannel: View {
    let row: BossDossierBoard.ResistanceRow
    @State private var filled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tint = row.percent < 0 ? PublicColor.up : row.percent > 0 ? PublicColor.down : PublicColor.muted
        let short = CodexFormat.attributeShortName(row.attribute)
        let offset = filled ? -row.clampedFraction * 42 : 0
        VStack(spacing: 6) {
            Text(CodexFormat.resistance(row.percent))
                .publicText(PublicTextStyle(13, .bold, tabular: true, color: tint))
            ZStack {
                ticks
                Capsule().fill(PublicColor.tabFaceTop).frame(width: 4, height: 84)
                Rectangle()
                    .fill(tint)
                    .frame(width: 4, height: abs(offset))
                    .offset(y: offset / 2)
                RoundedRectangle(cornerRadius: PublicRadius.pip)
                    .fill(row.percent == 0 ? PublicColor.chromeGraphiteInk : PublicColor.chromePolishedLit)
                    .frame(width: 22, height: 8)
                    .overlay { Rectangle().fill(PublicColor.black.opacity(0.5)).frame(width: 14, height: 1) }
                    .offset(y: offset)
            }
            .frame(height: 100)
            VStack(spacing: 4) {
                CodexAssetIcon(url: CodexArtwork.icon(for: row.attribute), fallback: String(short.prefix(1)), size: 18)
                    .opacity(row.percent == 0 ? 0.55 : 1)
                Text(short).publicText(PublicTextStyle(10, .semibold, tracking: 0.06,
                                                       color: row.percent == 0 ? PublicColor.muted : PublicColor.text))
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.attribute.rawValue) resistance \(CodexFormat.percent(row.percent))")
        .onAppear {
            withAnimation(PublicMotion.unlessReduced(PublicMotion.fill, reduceMotion)) { filled = true }
        }
    }

    private var ticks: some View {
        Canvas { context, size in
            for y in [CGFloat(29), 50, 71] {
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(line, with: .color(.white.opacity(y == 50 ? 0.18 : 0.05)),
                               style: StrokeStyle(lineWidth: 1, dash: y == 50 ? [2, 3] : []))
            }
        }
    }
}

struct BossRunsPanel: View {
    let board: BossDossierBoard
    let format: EndgameFormat
    let presentBuild: (AgentID) -> Void
    let openCycle: (Int) -> Void
    let select: (BossDossierTab) -> Void

    var body: some View {
        if board.runs.isEmpty {
            let listed = board.stageBrief != nil
            BossDossierEmpty(kind: .runs, title: "No saved runs",
                             message: "After you fight \(board.shortName) in Deadly Assault, refresh Endgame to see your score and team here.",
                             actionTitle: listed ? "View stage" : "View Boss Intel") {
                select(listed ? .thisCycle : .bossIntel)
            }
        } else if board.currentRuns.isEmpty, board.stageBrief != nil {
            Label("No run this cycle", systemImage: "calendar.badge.minus").publicText(PublicType.rowTitle)
        }
        if let cycle = board.runCycle, !board.currentRuns.isEmpty {
            Text("THIS CYCLE · \(format.range(cycle.opens, cycle.closes).uppercased())")
                .publicText(CodexSheetStyle.kicker)
            ForEach(board.currentRuns) { run in
                runCard(run)
            }
            Button {
                openCycle(cycle.id)
            } label: {
                HStack(spacing: 8) {
                    Text("Cycle total").publicText(PublicTextStyle(15))
                    Spacer(minLength: 4)
                    Text(EndgameFormat.number(cycle.score)).publicText(PublicTextStyle(13, .bold, tabular: true))
                    Text("\(cycle.stars)★" + (cycle.rankPercent.map { " · top \($0.formatted(.number.precision(.fractionLength(0...1))))%" } ?? ""))
                        .publicText(CodexStyle.detail)
                    Image(systemName: "chevron.right").publicText(CodexStyle.muted)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(AgentsPressStyle())
            .accessibilityIdentifier("bossDossier.endgame")
        }
        if !board.earlierRuns.isEmpty {
            if board.stageBrief != nil || !board.currentRuns.isEmpty { EndgameHairline() }
            Text("OTHER CYCLES").publicText(CodexSheetStyle.kicker)
        }
        ForEach(board.earlierRuns) { run in
            Button { openCycle(run.cycleID) } label: {
                HStack(spacing: 8) {
                    Text(format.range(run.opens, run.closes)).publicText(CodexStyle.detail)
                    Spacer()
                    EndgameStars(lit: run.stars, size: 12)
                    Text(EndgameFormat.number(run.score)).publicText(PublicTextStyle(13, .bold, tabular: true))
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(AgentsPressStyle())
        }
    }

    private func runCard(_ run: BossDossierBoard.RunEntry) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                if let date = run.challengedAt {
                    let stamp = CachedFormatters.shared.date(date, format: "EEE d MMM · HH:mm",
                                                             locale: CodexFormat.locale, timeZone: format.timeZone)
                    Text(stamp.uppercased()).publicText(CodexSheetStyle.kicker)
                }
                Spacer(minLength: 4)
                if let stage = board.stageBrief {
                    let mode = run.isAdversity ? "ADVERSITY" : board.stageNumber.map { "STAGE \($0)" } ?? "TRIAL"
                    Text("\(mode) · LV \(stage.enemyLevel)").publicText(CodexSheetStyle.kicker)
                }
            }
            score(run)
            if let lineup = run.lineup { team(lineup) }
            ForEach(run.buffs, id: \.name) { buff in
                EndgameHairline()
                BossRunBuff(buff: buff)
            }
        }
    }

    private func score(_ run: BossDossierBoard.RunEntry) -> some View {
        let ink = PublicColor.a1Green
        return HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SCORE").publicText(PublicTextStyle(10, tracking: 0.08, color: ink.opacity(0.75)))
                Text(EndgameFormat.number(run.score))
                    .publicText(PublicTextStyle(36, .bold, tracking: -0.01, tabular: true, color: ink))
                    .publicRoll(run.score)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { index in
                        EndgameStarShape()
                            .fill(index < run.stars ? PublicColor.a1Green : PublicColor.a1Green.opacity(0.18))
                            .frame(width: 16, height: 16)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(run.stars) of 3 stars")
                Text("\(run.stars) OF 3").publicText(PublicTextStyle(9, tracking: 0.08, color: ink))
            }
            .padding(.bottom, 4)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .publicSurface(.lcdReadout)
    }

    private func team(_ lineup: EndgameLineup) -> some View {
        HStack(spacing: 6) {
            ForEach(lineup.agents) { agent in
                Button { presentBuild(AgentID(agent.id)) } label: { face(agent) }
                    .buttonStyle(AgentsPressStyle())
            }
            if let bangboo = lineup.bangboo {
                Rectangle().fill(PublicColor.glassHairline).frame(width: 1, height: 36)
                face(bangboo)
            }
        }
    }

    private func face(_ face: EndgameFace) -> some View {
        VStack(spacing: 5) {
            CodexAssetIcon(url: face.art, fallback: String(face.name.prefix(1)), size: 48)
                .background(PublicColor.bezel, in: Circle())
                .clipShape(Circle())
            Text(face.name).publicText(PublicTextStyle(11, color: PublicColor.figureDim))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct BossRunBuff: View {
    let buff: AssaultCycle.Buff
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(PublicMotion.reducedToFade(PublicMotion.passLatch, reduceMotion)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    CodexAssetIcon(url: buff.icon, fallback: String(buff.name.prefix(1)), size: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("STAGE BUFF").publicText(CodexSheetStyle.kicker)
                        Text(buff.name).publicText(PublicType.rowTitle)
                    }
                    Spacer(minLength: 0)
                    if !buff.text.isEmpty {
                        Image(systemName: "chevron.down").publicText(CodexStyle.detail)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(AgentsPressStyle())
            .disabled(buff.text.isEmpty)
            .accessibilityValue(buff.text.isEmpty ? "" : expanded ? "Expanded" : "Collapsed")
            .sensoryFeedback(PublicHaptics.selection, trigger: expanded)
            if expanded {
                Text(buff.text).publicText(CodexSheetStyle.prose)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
    }
}
