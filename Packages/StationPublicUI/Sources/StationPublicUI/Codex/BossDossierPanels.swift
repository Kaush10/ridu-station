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

    var body: some View {
        if let stage = board.stageBrief {
            BossCycleReadout(board: board)
            mechanic(stage.stageMechanic)
            if !stage.performanceRule.text.isEmpty || !stage.targetScores.isEmpty {
                performance(stage)
            }
            if let buffs = board.cycleBrief?.selectableBuffs, !buffs.isEmpty {
                buffRows(buffs)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("NOT IN CURRENT CYCLE").publicText(CodexSheetStyle.kicker)
                Text("No active Deadly Assault stage brief is listed for \(board.bossName).")
                    .publicText(CodexStyle.detail)
                MetalKey("View Boss Intel", compact: true, action: showIntel)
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
        .background(PublicColor.lcdGlass, in: .rect(cornerRadius: PublicRadius.instrument))
    }

    private func buffRows(_ buffs: [CycleBuff]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("CYCLE BUFFS · PICK 1 PER RUN").publicText(CodexSheetStyle.kicker)
                Spacer()
                Button("All \(buffs.count) ›") { openBuffs(nil) }
                    .publicText(PublicTextStyle(13, .semibold, color: PublicColor.detail))
                    .buttonStyle(.plain)
            }
            ForEach(buffs, id: \.name) { buff in
                Button { openBuffs(buff.name) } label: {
                    HStack(spacing: 10) {
                        CodexAssetIcon(url: buff.iconURL, fallback: String(buff.name.prefix(1)), size: 20)
                        Text(buff.name).publicText(PublicTextStyle(14, .semibold))
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").publicText(CodexStyle.muted)
                    }
                    .frame(minHeight: 38)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                if buff.name != buffs.last?.name { EndgameHairline() }
            }
        }
        .padding(.horizontal, 2)
    }
}

struct BossIntelPanel: View {
    let board: BossDossierBoard
    @Binding var phaseIndex: Int
    let offline: Bool
    let retry: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let phase = board.phases.indices.contains(phaseIndex) ? board.phases[phaseIndex] : board.phases.first
        specs(phase)
        resistances(phase)
        BossStunReadout(duration: phase?.stunDuration, multiplier: phase?.stunMultiplier).id("boss.stun")
        if let intel = board.intel {
            let overview = intel.combatOverview ?? intel.overview
            if !overview.text.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("BATTLE OVERVIEW").publicText(CodexSheetStyle.kicker)
                        Text("Combat Intel").publicText(CodexSheetStyle.cardTitle)
                    }
                    CodexProse(paragraphs: overview.paragraphs)
                }
                .codexCard()
            }
            if intel.combatOverview != nil, let notes = intel.fieldNotes {
                CodexLoreBlock(title: "Field Notes", pullQuote: notes.pullQuote.text, paragraphs: notes.body.paragraphs,
                               closingQuote: notes.closingQuote?.text, attribution: notes.attribution)
                    .id("boss.notes")
            }
        } else if !board.bossName.contains("???") {
            VStack(alignment: .leading, spacing: 10) {
                Text("BATTLE OVERVIEW").publicText(CodexSheetStyle.kicker)
                if board.isLoadingIntel {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Loading boss intel…").publicText(CodexStyle.detail)
                    }
                } else {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(offline ? "Offline · no saved boss intel" : "Boss intel unavailable")
                                .publicText(PublicType.rowTitle)
                            if !board.hasCatalogEntry {
                                Text("\(board.bossName) has no catalog entry yet, so only its name and stage brief show.")
                                    .publicText(CodexStyle.detail)
                            }
                        }
                        Spacer(minLength: 0)
                        MetalKey("Retry", compact: true, action: retry)
                            .accessibilityLabel("Retry loading boss intel")
                    }
                }
            }
            .codexCard()
            .transition(.opacity)
            .animation(PublicMotion.headFade, value: board.isLoadingIntel)
        }
    }

    private func specs(_ phase: BossPhaseStats?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if board.phases.count > 1 {
                    HStack(spacing: 2) {
                        ForEach(Array(board.phases.enumerated()), id: \.offset) { index, item in
                            Button {
                                withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) { phaseIndex = index }
                            } label: {
                                Text(item.name ?? "Phase \(item.phase)")
                                    .publicText(PublicTextStyle(13, phaseIndex == index ? .bold : .semibold,
                                                               color: phaseIndex == index ? PublicColor.text : PublicColor.detail))
                                    .frame(minWidth: 74, minHeight: 32)
                                    .padding(.horizontal, 5)
                                    .background(phaseIndex == index ? PublicColor.machined : .clear,
                                                in: .rect(cornerRadius: PublicRadius.lcd))
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(phaseIndex == index ? .isSelected : [])
                        }
                    }
                    .padding(2)
                    .background(PublicColor.ground, in: .rect(cornerRadius: PublicRadius.well))
                    .sensoryFeedback(PublicHaptics.selection, trigger: phaseIndex)
                }
                Spacer(minLength: 4)
                Text("Wiki base stats").publicText(PublicTextStyle(13, .semibold, color: PublicColor.detail))
            }
            HStack(spacing: 0) {
                stat("HP", phase?.hp)
                stat("ATK", phase?.attack)
                stat("DEF", phase?.defense)
                stat("DAZE", phase?.daze)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .publicSurface(.lcdReadout)
        }
    }

    private func stat(_ label: String, _ value: Int?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).publicText(PublicTextStyle(10, .medium, tracking: 0.1, color: PublicColor.a1Green.opacity(0.56)))
            Text(value.map(EndgameFormat.number) ?? "–")
                .publicText(PublicTextStyle(15, .semibold, tabular: true,
                                           color: value == nil ? PublicColor.faint : PublicColor.lcdInk))
                .publicRoll(value)
                .publicGlow(PublicColor.lcdInk.opacity(value == nil ? 0 : 0.4), radius: 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private func resistances(_ phase: BossPhaseStats?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(phase.map { "RESISTANCE · PHASE \($0.phase)" } ?? "RESISTANCE")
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

private struct BossStunReadout: View {
    let duration: TimeInterval?
    let multiplier: Double?

    var body: some View {
        let text = [
            duration.map { CodexFormat.stunDuration($0) },
            multiplier.map { "\(CodexFormat.stunMultiplier($0)) DMG" },
        ].compactMap { $0 }.joined(separator: " · ")
        let hasWindow = !text.isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(text.isEmpty ? "STUN WINDOW —" : "STUN \(text)")
                    .publicText(PublicTextStyle(13, .semibold, tracking: 0.04, color: hasWindow ? PublicColor.lcdInk : PublicColor.faint))
                    .publicGlow(PublicColor.lcdInk.opacity(hasWindow ? 0.4 : 0), radius: 6)
                Spacer(minLength: 0)
                Text("WINDOW").publicText(CodexSheetStyle.kicker, color: PublicColor.a1Green.opacity(0.56))
            }
            HStack(spacing: 4) {
                ForEach(0..<12, id: \.self) { _ in
                    Rectangle()
                        .fill(hasWindow ? PublicColor.lcdInk : PublicColor.lampOff)
                        .frame(height: 12)
                }
            }
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.top, 11)
        .padding(.bottom, 12)
        .publicSurface(.lcdReadout)
    }
}

struct BossRunsPanel: View {
    let board: BossDossierBoard
    let format: EndgameFormat
    let presentBuild: (AgentID) -> Void
    let openCycle: (Int) -> Void

    var body: some View {
        if let cycle = board.cycleBrief, board.stageBrief != nil {
            Text("THIS CYCLE · \(format.range(cycle.startsAt, cycle.endsAt).uppercased())")
                .publicText(CodexSheetStyle.kicker)
        }
        if board.stageBrief != nil {
            if board.currentRuns.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    score(nil)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No \(board.shortName) run this cycle").publicText(PublicType.rowTitle)
                        Text("Your score, stars, team and buff land here after the next Endgame read.")
                            .publicText(CodexStyle.detail)
                    }
                }
                .codexCard()
            } else {
                ForEach(board.currentRuns) { run in
                    runCard(run)
                }
            }
        }
        if let cycle = board.runCycle, !board.currentRuns.isEmpty {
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
            .buttonStyle(.plain)
            .accessibilityIdentifier("bossDossier.endgame")
        }
        HStack {
            Text("Earlier cycles").publicText(PublicTextStyle(15))
            Spacer(minLength: 4)
            if board.earlierRuns.isEmpty { Text("No \(board.shortName) runs kept yet").publicText(CodexStyle.detail) }
        }
        .frame(minHeight: 44)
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
            .buttonStyle(.plain)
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
                HStack(spacing: 10) {
                    CodexAssetIcon(url: buff.icon, fallback: String(buff.name.prefix(1)), size: 20)
                    Text("\(buff.name)  \(buff.text)").publicText(CodexStyle.detail)
                }
            }
        }
        .codexCard()
    }

    private func score(_ run: BossDossierBoard.RunEntry?) -> some View {
        let ink = run == nil ? PublicColor.dimMetal : PublicColor.a1Green
        return HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SCORE").publicText(PublicTextStyle(9, tracking: 0.08, color: ink.opacity(0.75)))
                Text(run.map { EndgameFormat.number($0.score) } ?? "-,---")
                    .publicText(PublicTextStyle(36, .bold, tracking: -0.01, tabular: true, color: ink))
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { index in
                        EndgameStarShape()
                            .fill(index < (run?.stars ?? 0) ? PublicColor.a1Green : PublicColor.a1Green.opacity(0.18))
                            .frame(width: 16, height: 16)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(run?.stars ?? 0) of 3 stars")
                Text(run.map { "\($0.stars) OF 3" } ?? "NO RUN").publicText(PublicTextStyle(9, tracking: 0.08, color: ink))
            }
            .padding(.bottom, 4)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .background(PublicColor.lcdGlass, in: .rect(cornerRadius: PublicRadius.drawerTile))
    }

    private func team(_ lineup: EndgameLineup) -> some View {
        HStack(spacing: 10) {
            ForEach(lineup.agents) { agent in
                Button { presentBuild(AgentID(agent.id)) } label: { face(agent, width: 58) }
                    .buttonStyle(.plain)
            }
            if let bangboo = lineup.bangboo {
                Rectangle().fill(PublicColor.glassHairline).frame(width: 1, height: 36)
                face(bangboo, width: 66)
            }
        }
    }

    private func face(_ face: EndgameFace, width: CGFloat) -> some View {
        VStack(spacing: 5) {
            CodexAssetIcon(url: face.art, fallback: String(face.name.prefix(1)), size: 48)
                .background(PublicColor.bezel, in: Circle())
                .clipShape(Circle())
            Text(face.name).publicText(PublicTextStyle(11, color: PublicColor.figureDim))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(width: width)
    }
}
