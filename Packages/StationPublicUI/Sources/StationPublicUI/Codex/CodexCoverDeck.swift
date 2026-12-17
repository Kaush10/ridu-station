import StationCore
import StationDesignKit
import SwiftUI

struct CodexCoverDeck: View {
    let cover: CodexCover
    let category: CodexCategory
    let counts: [CodexCategory: Int]
    let loading: String?
    @Binding var tokens: [CodexSearchToken]
    let select: (CodexCategory) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: -AgentsOnDeckLayout.tuck) {
            CodexCoverSlab(cover: cover, category: category, loading: loading, tokens: $tokens)
                .deckPager(page: step)
                .zIndex(1)
            HStack(spacing: CodexCoverLayout.tabGap) {
                ForEach(CodexCategory.allCases) { tab($0) }
            }
            .padding(.leading, CodexCoverLayout.tabInset)
            .frame(width: AgentsOnDeckLayout.width, height: AgentsOnDeckLayout.tabHeight, alignment: .leading)
        }
        .modifier(AgentsDeckFit(height: CodexCoverLayout.height))
    }

    private func tab(_ item: CodexCategory) -> some View {
        let on = item == category
        let ink = on ? PublicColor.chromePolishedInk : PublicColor.a1Green
        return Button { if !on { select(item) } } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(CodexCoverLayout.tabTitle(item))
                    .fixedPublicFont(.lcd(10, on ? .bold : .semibold))
                    .foregroundStyle(ink.opacity(on ? CodexCoverLayout.selectedLabel : PublicInkLevel.label))
                    .frame(height: 12)
                Text("\(counts[item] ?? 0)")
                    .fixedPublicFont(.lcd(13, on ? .bold : .semibold))
                    .foregroundStyle(ink)
                    .frame(height: 16)
            }
            .lineLimit(1)
            .padding(.horizontal, CodexCoverLayout.tabPadding)
            .padding(.bottom, CodexCoverLayout.tabFloor)
            .frame(width: CodexCoverLayout.tabWidth, height: AgentsOnDeckLayout.tabHeight, alignment: .bottomLeading)
            .background {
                DeckSlab.darkTab.equatable()
                DeckSlab.satinTab.equatable().opacity(on ? 1 : 0)
            }
            .animation(PublicMotion.light, value: on)
            .transaction { if reduceMotion { $0.animation = nil } }
            .contentShape(.rect)
        }
        .buttonStyle(DeckTabPressStyle(selected: on))
        .accessibilityLabel(item.title)
        .accessibilityValue("\(counts[item] ?? 0)")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("codex.category.\(item.rawValue)")
    }

    private func step(_ by: Int) {
        let all = CodexCategory.allCases
        guard let index = all.firstIndex(of: category), all.indices.contains(index + by) else { return }
        select(all[index + by])
    }
}

private struct CodexCoverSlab: View {
    let cover: CodexCover
    let category: CodexCategory
    let loading: String?
    @Binding var tokens: [CodexSearchToken]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                window(height: 12, motion: PublicMotion.todayScreenIn) {
                    TodayLCDText(cover.kicker, size: 10, weight: .medium, tracking: 0.14, ink: PublicColor.muted)
                        .lineLimit(1)
                }
                window(height: 44, motion: PublicMotion.number) {
                    HStack(alignment: .bottom, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            DeckChromeLetters(text: "\(cover.figure)", size: 40, lineHeight: 44)
                            Text(cover.unit).publicText(PublicType.unitLarge).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        side
                    }
                }
            }
            well
        }
        .padding(EdgeInsets(top: 14, leading: PublicMetric.slabPadding, bottom: PublicMetric.slabPadding,
                            trailing: PublicMetric.slabPadding))
        .frame(width: AgentsOnDeckLayout.width, height: CodexCoverLayout.cover, alignment: .top)
        .background { PublicSlabBacking(cornerRadius: DeckSlab.radius, contact: true) }
        .contentShape(.rect(cornerRadius: DeckSlab.radius))
        .accessibilityElement(children: cover.specialty == nil ? .ignore : .contain)
        .accessibilityLabel("\(cover.figure) \(cover.unit)")
        .accessibilityValue(loading ?? summary)
        .accessibilityHint("Swipe up or down to change category")
    }

    /// Each line rolls within its own aperture. Keep the slab, keys and LCD glass stationary.
    private func window(height: CGFloat, motion: Animation, @ViewBuilder line: () -> some View) -> some View {
        ZStack(alignment: .leading) {
            line()
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: height)
                .id(category)
                .transition(reduceMotion ? .opacity : .push(from: .bottom))
        }
        .frame(height: height)
        .clipped()
        .animation(reduceMotion ? PublicMotion.wellReduced : motion, value: category)
    }

    @ViewBuilder private var side: some View {
        if cover.specialty != nil {
            HStack(spacing: 0) {
                ForEach([Rarity.s, .a, .b], id: \.self) { rank in
                    HStack(spacing: 3) {
                        Text(rank.rawValue).publicText(PublicTextStyle(12, .heavy, expanded: true, color: SearchRankStamp.ink(rank)))
                        Text("\(cover.ranks[rank, default: 0])").publicText(PublicTextStyle(11, tabular: true, color: PublicColor.muted))
                    }
                    .frame(width: 44, height: 28)
                }
            }
            .padding(2)
            .background(PublicColor.black, in: .rect(cornerRadius: PublicRadius.lcd))
        } else if let label = cover.sideLabel, let value = cover.sideValue {
            VStack(alignment: .trailing, spacing: 3) {
                TodayLCDText(label, size: 10, weight: .semibold, tracking: 0.08, ink: PublicColor.muted)
                    .frame(height: 12)
                if loading != nil {
                    PublicLoadingLine(width: 64, height: 16)
                } else {
                    Text(value).publicText(PublicType.tileName).frame(height: 16)
                }
            }
            .lineLimit(1)
            .padding(.bottom, 4)
        }
    }

    @ViewBuilder private var well: some View {
        if let specialty = cover.specialty {
            HStack(spacing: 2) {
                ForEach(CodexStyle.filterSpecialties, id: \.self) { item in
                    let selected = item == specialty
                    Button {
                        tokens = selected ? [] : [.specialty(item)]
                    } label: {
                        HStack(spacing: 6) {
                            OfficialIcon(item, size: 16)
                            if selected { Text(item.rawValue).publicText(PublicTextStyle(13, .bold)) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .frame(width: selected ? 100 : nil)
                        .background(selected ? Color(rgba: 0x3A3D44FF) : .clear, in: .rect(cornerRadius: PublicRadius.lcd))
                        .contentShape(.rect)
                    }
                    .buttonStyle(AgentsPressStyle())
                    .accessibilityLabel(item.rawValue)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(2)
            .background(PublicColor.black, in: .rect(cornerRadius: PublicRadius.instrument))
            .sensoryFeedback(PublicHaptics.selection, trigger: specialty)
        } else {
            ZStack {
                readout
                    .id(category)
                    .transition(CodexCoverLayout.replaceText(reduceMotion: reduceMotion, enter: PublicMotion.wellInkBeat))
            }
            .padding(.horizontal, 12)
            .frame(height: CodexCoverLayout.well)
            .background { PublicSurface.lcdReadout.equatable() }
        }
    }

    private var readout: some View {
        HStack(spacing: 8) {
            if let loading {
                PublicLoadingIndicator(loading)
                CodexWellText(loading.uppercased())
                Spacer(minLength: 0)
            } else {
                CodexWellText(cover.well.lead)
                Spacer(minLength: 0)
                CodexWellText(cover.well.trail)
            }
        }
    }

    private var summary: String {
        let side = cover.sideLabel.map { "\($0.capitalized) \(cover.sideValue ?? "")" }
        return [side, cover.well.lead, cover.well.trail].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

struct CodexWellText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        PublicLCDText(text, size: 11, weight: .bold)
            .tracking(11 * 0.08)
            .foregroundStyle(PublicColor.a1Green)
            .publicGlow(PublicColor.a1Green.opacity(PublicInkLevel.glow), radius: 3)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(height: 14)
    }
}

nonisolated enum CodexCoverLayout {
    static let cover: CGFloat = 136
    static let well: CGFloat = 32
    static let tabWidth: CGFloat = 68
    static let tabGap: CGFloat = 3
    static let tabInset: CGFloat = 8
    static let tabPadding: CGFloat = 7
    static let tabFloor: CGFloat = 11
    static let selectedLabel: Double = 0xB3 / 255
    static var height: CGFloat { cover + AgentsOnDeckLayout.peek }

    static func replaceText(reduceMotion: Bool, enter: Animation) -> AnyTransition {
        if reduceMotion { return .opacity.animation(PublicMotion.wellReduced) }
        return .asymmetric(insertion: .opacity.animation(enter.delay(0.07)),
                           removal: .opacity.animation(PublicMotion.wellPageOut))
    }

    static func tabTitle(_ category: CodexCategory) -> String {
        switch category {
        case .bosses: "BOSSES"
        case .wEngines: "ENGINES"
        case .driveDiscs: "DISCS"
        case .bangboos: "BANGBOOS"
        case .agents: "AGENTS"
        }
    }
}
