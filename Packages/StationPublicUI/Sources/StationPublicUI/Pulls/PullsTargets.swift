import StationCore
import StationDesignKit
import SwiftUI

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
        .buttonStyle(EventsPressStyle(feel: PublicHaptics.metalKey))
        .frame(minHeight: 44)
    }
}
