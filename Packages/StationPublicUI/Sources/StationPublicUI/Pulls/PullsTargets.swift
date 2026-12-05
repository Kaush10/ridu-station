import StationCore
import StationDesignKit
import SwiftUI

/// Paper `1DZU-1`.
struct PullsTargetsCard: View {
    let targets: [PullsBoard.Target]
    let hint: String?
    let markPulled: (PullTarget) -> Void
    let add: () -> Void
    @State private var adds = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if targets.isEmpty {
                Text("Pick who you want. Odds fill in from your pity and income.")
                    .publicText(PullsStyle.detail)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 14)
                Button(action: addTarget) {
                    HStack {
                        Label("Add target", systemImage: "plus").labelStyle(.titleAndIcon)
                            .publicText(PullsStyle.cardTitle)
                        Spacer(minLength: 8)
                        if let hint { Text(hint).publicText(PullsStyle.muted).lineLimit(1) }
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .publicSurface(.metalKey(shape: .rounded(14)))
                }
                .buttonStyle(PullsPressStyle())
            } else {
                ForEach(targets) { target in
                    PullsTargetRow(target: target) { markPulled(target.target) }
                    PullsHairline().padding(.leading, 26)
                }
                Button(action: addTarget) {
                    HStack(spacing: 12) {
                        Color.clear.frame(width: 14)
                        Image(systemName: "plus")
                            .fixedPublicFont(.symbol(16, .medium))
                            .foregroundStyle(PublicColor.muted)
                            .frame(width: 52, height: 52)
                            .publicSurface(.well(radius: 14))
                        Text("Add an agent or W-Engine").publicText(PullsStyle.body.colored(PublicColor.detail))
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12)
                    .contentShape(.rect)
                }
                .buttonStyle(PullsPressStyle())
            }
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: targets.isEmpty ? 16 : 4, trailing: 16))
        .publicSurface(.slab())
        .sensoryFeedback(PublicHaptics.metalKey, trigger: adds)
    }

    private func addTarget() {
        adds += 1
        add()
    }
}

private struct PullsTargetRow: View {
    let target: PullsBoard.Target
    let markPulled: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(target.number)").publicText(PullsStyle.number).frame(width: 14, alignment: .leading)
                .padding(.top, 18)
            AgentsPortrait(name: target.name, art: target.art, attribute: target.attribute, radius: 14,
                           monogram: 18)
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(target.name).publicText(PullsStyle.rowTitle).lineLimit(1)
                    Spacer(minLength: 8)
                    PublicFigure("\(target.percent)", unit: "%", style: PullsStyle.percent,
                                 unitStyle: PullsStyle.percentUnit, color: PullsStyle.color(target.tone))
                        .publicRoll(number: Double(target.percent))
                }
                Text(target.detail).publicText(PullsStyle.detail).fixedSize(horizontal: false, vertical: true)
                PullsMeter(fraction: target.probability, tone: target.tone)
                    .animation(PublicMotion.unlessReduced(PublicMotion.fill, reduceMotion), value: target.probability)
                    .padding(.top, 2)
                if target.canMarkPulled || target.bannerNote != nil {
                    HStack(spacing: 10) {
                        if target.canMarkPulled { PullsMarkPulledKey(action: markPulled) }
                        if let note = target.bannerNote { Text(note).publicText(PullsStyle.muted) }
                    }
                }
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .contain)
    }
}

/// Paper `1EQ2-1`.
struct PullsOnNow: View {
    let onNow: PullsBoard.OnNow

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(onNow.cards, id: \.self) { card in PullsBannerCard(card: card) }
            }
            if !onNow.aRank.isEmpty {
                HStack(spacing: 12) {
                    HStack(spacing: -10) {
                        ForEach(onNow.aRank.prefix(2), id: \.self) { name in
                            AgentsPortrait(name: name, art: nil, radius: 10, monogram: 12)
                                .frame(width: 34, height: 34)
                        }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(onNow.aRankTitle).publicText(PullsStyle.cardTitle).lineLimit(1)
                        Text(onNow.aRankDetail).publicText(PullsStyle.muted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .publicSurface(.slab(shape: .continuous(16)))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct PullsBannerCard: View {
    let card: PullsBoard.OnNow.Card

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AgentsPortrait(name: card.agent.name, art: card.agent.art, attribute: card.agent.attribute,
                           radius: PublicRadius.bannerScreen, depth: .card, monogram: 44)
                .frame(height: 212)
            RarityLine(.s).padding(.top, 10)
            HStack(alignment: .firstTextBaseline) {
                Text(card.agent.name).publicText(PullsStyle.cardTitle).lineLimit(1)
                Spacer(minLength: 4)
                if let target = card.agent.target {
                    HStack(spacing: 4) {
                        PullsDot(color: PullsStyle.green, size: 5)
                        Text(target).publicText(PullsStyle.keyLabel.colored(PullsStyle.green))
                    }
                }
            }
            .padding(.top, 8)
            Text(card.agent.detail).publicText(PullsStyle.muted).lineLimit(1)
            if let engine = card.wEngine {
                HStack(spacing: 8) {
                    AgentsPortrait(name: engine.name, art: engine.art, radius: 8, monogram: 10)
                        .frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(engine.name).publicText(PullsStyle.detail.colored(PublicColor.text)).lineLimit(1)
                        Text(engine.target.map { "W-Engine · \($0)" } ?? "W-Engine")
                            .publicText(PullsStyle.caption).lineLimit(1)
                    }
                }
                .padding(.top, 10)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab(shape: .rounded(PublicRadius.banner)))
        .accessibilityElement(children: .combine)
    }
}

/// Paper `1F9X-1`.
struct PullsNextPhase: View {
    let next: PullsBoard.NextPhase
    let add: (PullTarget) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(next.rows.enumerated()), id: \.element) { index, row in
                if index > 0 { PullsHairline().padding(.leading, 64) }
                HStack(spacing: 12) {
                    AgentsPortrait(name: row.agent.name, art: row.agent.art, attribute: row.agent.attribute,
                                   radius: 12, monogram: 16)
                        .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.agent.name).publicText(PullsStyle.cardTitle)
                        Text(row.banner).publicText(PullsStyle.detail).lineLimit(1)
                        Text("Exclusive channel").publicText(PullsStyle.muted)
                    }
                    Spacer(minLength: 8)
                    if let target = row.agent.target {
                        Text(target).publicText(PullsStyle.keyLabel.colored(PullsStyle.amber))
                    } else if let addable = row.addable {
                        PullsStepKey(symbol: "plus", label: "Add \(row.agent.name) as a target", size: 32) {
                            add(addable)
                        }
                    }
                }
                .padding(.vertical, 10)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .publicSurface(.slab())
    }
}

/// Paper `1FHD-1`.
struct PullsHistoryRow: View {
    let history: PullsBoard.History
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 0) {
                stat(PublicFigure("\(history.won)", unit: " of \(history.played)", style: PullsStyle.statFigure,
                                  unitStyle: PullsStyle.percentUnit.colored(PublicColor.muted)),
                     "50/50s won")
                stat(PublicFigure(history.average.map { String(format: "%.1f", $0) } ?? "–",
                                  style: PullsStyle.statFigure), "Avg S-rank pity")
                stat(percentile, "Luck percentile")
                Image(systemName: "chevron.right")
                    .fixedPublicFont(.symbol(13, .semibold))
                    .foregroundStyle(PublicColor.faint)
            }
            .padding(16)
            .publicSurface(.slab())
            .contentShape(.rect)
        }
        .buttonStyle(PullsPressStyle())
        .accessibilityHint("Opens your pull history")
    }

    @ViewBuilder private var percentile: some View {
        if let value = history.percentile {
            let ordinal = PullsFormat.ordinal(value)
            PublicFigure(ordinal.number, unit: ordinal.suffix, style: PullsStyle.statFigure,
                         unitStyle: PullsStyle.percentUnit)
        } else {
            PublicFigure("–", style: PullsStyle.statFigure)
        }
    }

    private func stat(_ figure: some View, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            figure
            Text(label).publicText(PullsStyle.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct PullsMarkPulledKey: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Mark pulled", systemImage: "checkmark")
                .publicText(PullsStyle.keyLabel)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .publicSurface(.metalKey())
        }
        .buttonStyle(PullsPressStyle())
        .frame(minHeight: 44)
    }
}
