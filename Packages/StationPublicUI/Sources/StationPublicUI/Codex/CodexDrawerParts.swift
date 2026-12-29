import StationCore
import StationDesignKit
import SwiftUI

enum CodexSheetStyle {
    static let kicker = PublicTextStyle(10, tracking: 0.08, color: PublicColor.muted)
    static let cardTitle = PublicTextStyle(20, .bold)
    static let prose = PublicTextStyle(15, color: PublicColor.figureDim)
    static let cardRadius: CGFloat = 24
    static let litGreen = PublicColor.a1Green
    static let readout = AgentSheetStyle.lcd(PublicRadius.drawerTile)
    static let card = PublicSurface.slab(shape: .continuous(cardRadius))
    static let face = flat(PublicColor.bezel, shape: .capsule)

    static func flat(_ ink: Color, shape: PublicShape, glass: PublicGlassRole = .well) -> PublicSurface {
        PublicSurface(shape: shape, paints: [.solid(ink)], glassRole: glass)
    }
}

extension View {
    func codexCard(_ surface: PublicSurface = CodexSheetStyle.card) -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .publicSurface(surface)
    }
}

struct CodexSelection: View {
    let selected: Bool
    let namespace: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if selected {
            let key = PublicSurface.metalKey(shape: .rounded(PublicRadius.iconWell))
            if reduceMotion {
                key.transition(.opacity)
            } else {
                key.matchedGeometryEffect(id: "selection", in: namespace)
            }
        }
    }
}

struct CodexAssetIcon: View, Equatable {
    let url: URL?
    let fallback: String
    let size: CGFloat

    var body: some View {
        PublicRemoteImage(url, fit: true, knownSize: CGSize(width: size, height: size)) {
            Text(fallback).publicText(PublicTextStyle(size * 0.55, .semibold, color: PublicColor.figureDim))
                .lineLimit(1)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

enum CodexDrawerArt {
    static func rankCoin(_ rank: Rarity) -> URL? {
        switch rank {
        case .s: asset("b/bf/Icon_Item_Rank_S.png")
        case .a: asset("4/45/Icon_Item_Rank_A.png")
        case .b: asset("4/47/Icon_Item_Rank_B.png")
        case .unknown: nil
        }
    }

    static func skill(_ kind: SkillKind) -> URL? {
        switch kind {
        case .basic: asset("b/bb/Icon_Basic_Attack.png")
        case .dodge: asset("b/bb/Icon_Dodge.png")
        case .assist: asset("5/56/Icon_Assist_Attack.png")
        case .special: asset("d/dd/Icon_Special_Attack.png")
        case .chain: asset("2/20/Icon_Chain_Attack.png")
        case .core: asset("b/bc/Icon_Core_Skill.png")
        }
    }

    private static func asset(_ path: String) -> URL? {
        URL(string: "https://static.wikia.nocookie.net/zenless-zone-zero/images/\(path)/revision/latest")
    }
}

struct CodexProse: View {
    let paragraphs: [StructuredMechanic.Paragraph]
    var litVariables = false
    var rollValues = false
    var monospacedVariables = false
    var style = CodexSheetStyle.prose

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                let text = rendered(paragraph)
                    .publicText(style)
                    .lineSpacing(style.size >= 15 ? 4 : 2)
                    .fixedSize(horizontal: false, vertical: true)
                if rollValues {
                    text
                        .contentTransition(.identity)
                        .overlayPreferenceValue(Text.LayoutKey.self) { rollingValues(paragraph, over: $0.first) }
                        // The words change at once. Only the numbers, inside, bring their own animation back.
                        .transaction { $0.animation = nil }
                } else {
                    text
                }
            }
        }
    }

    private func rendered(_ paragraph: StructuredMechanic.Paragraph) -> Text {
        paragraph.spans.enumerated().reduce(Text("")) { line, item in
            let (index, span) = item
            let styled: Text = switch span.kind {
            case .keyword: Text(span.text).fontWeight(.semibold)
            case .variable where rollValues:
                // Holds the number's place, and reads it to VoiceOver, under the one that rolls.
                value(span).foregroundStyle(.clear).customAttribute(CodexValueSlot(span: index))
            case .variable: value(span)
            default: Text(span.text)
            }
            return Text("\(line)\(styled)")
        }
    }

    private func value(_ span: StructuredMechanic.Span) -> Text {
        // Digits of one width, so the words after a rolling number hold still while its length is the same.
        let text = (rollValues || monospacedVariables) ? Text(span.text).monospacedDigit() : Text(span.text)
        return litVariables ? text.fontWeight(.semibold).foregroundStyle(CodexSheetStyle.litGreen) : text
    }

    /// Each number as its own rolling text, set on the baseline of the slot the paragraph keeps for it.
    private func rollingValues(_ paragraph: StructuredMechanic.Paragraph, over anchored: Text.LayoutKey.AnchoredLayout?) -> some View {
        GeometryReader { area in
            ZStack(alignment: .topLeading) {
                Color.clear
                if let anchored {
                    let origin = area[anchored.origin]
                    let slots = CodexValueSlot.origins(in: anchored.layout)
                    ForEach(Array(paragraph.spans.enumerated()), id: \.offset) { index, span in
                        if let slot = slots[index] {
                            value(span)
                                .publicText(style)
                                .publicRoll(span.text)
                                .fixedSize()
                                .alignmentGuide(.leading) { $0[.leading] - origin.x - slot.x }
                                .alignmentGuide(.top) { $0[.firstTextBaseline] - origin.y - slot.y }
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Marks the span of a paragraph that a rolling number is drawn over.
nonisolated private struct CodexValueSlot: TextAttribute {
    let span: Int

    /// The left end of each marked span's baseline, by span.
    static func origins(in layout: Text.Layout) -> [Int: CGPoint] {
        var origins: [Int: CGPoint] = [:]
        for run in layout.lazy.flatMap({ $0 }) {
            guard let slot = run[CodexValueSlot.self], origins[slot.span] == nil else { continue }
            origins[slot.span] = run.typographicBounds.origin
        }
        return origins
    }
}

struct CodexLoreBlock: View {
    let title: String
    let pullQuote: String
    let paragraphs: [StructuredMechanic.Paragraph]
    var closingQuote: String?
    var attribution: String?
    var unit = "paragraph"

    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let count = paragraphs.count + (closingQuote == nil ? 0 : 1)
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased()).publicText(CodexSheetStyle.kicker)
            Text(pullQuote)
                .publicText(PublicTextStyle(16, .medium, italic: true, color: PublicColor.figureDim))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 12)
                .background(alignment: .leading) { Rectangle().fill(PublicColor.machined).frame(width: 2) }
            if count > 0 {
                Button {
                    withAnimation(PublicMotion.reducedToFade(PublicMotion.tabSnap, reduceMotion)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text(expanded ? "Show less" : "\(count) more \(unit)\(count == 1 ? "" : "s")")
                        StationDisclosure(expanded: expanded)
                    }
                    .publicText(PublicTextStyle(13, .semibold, color: PublicColor.figureDim))
                    .frame(maxWidth: .infinity, minHeight: PublicMetric.tap, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(AgentsPressStyle())
                .sensoryFeedback(PublicHaptics.selection, trigger: expanded)
            }
            if expanded {
                CodexProse(paragraphs: paragraphs)
                if let closingQuote {
                    Text(closingQuote)
                        .publicText(PublicTextStyle(15, italic: true, color: PublicColor.figureDim))
                    if let attribution { Text(attribution).publicText(CodexStyle.muted) }
                }
            }
        }
        .codexCard(.drawerGroup(radius: CodexSheetStyle.cardRadius))
    }
}

struct CodexLoadingRows: View {
    var widths: [CGFloat] = [1, 0.78, 0.9]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(widths.enumerated()), id: \.offset) { _, width in
                GeometryReader { area in
                    RoundedRectangle(cornerRadius: PublicRadius.indicator)
                        .fill(PublicColor.bezel)
                        .frame(width: area.size.width * width)
                }
                .frame(height: 8)
            }
        }
        .accessibilityHidden(true)
    }
}

struct CodexLoadingCard: View {
    let heading: String
    let subject: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(heading).publicText(CodexSheetStyle.kicker)
            CodexLoadingRows()
            CodexLoadingStatus(subject: subject)
        }
        .codexCard()
    }
}

struct CodexCatalogHero<Identity: View, Action: View>: View {
    let art: URL?
    @Environment(\.stationSheetSurface) private var surface
    let framing: DrawerArtFraming
    let artID: String
    let position: Int?
    let count: Int
    let page: (Int) -> Void
    @ViewBuilder let identity: () -> Identity
    @ViewBuilder let action: () -> Action

    var body: some View {
        Color.clear
        .frame(height: 232)
        .overlay(alignment: .topLeading) {
            FramedArtwork(url: art, slot: ArtworkSlot(framing.kind, .drawer, artID),
                          framing: framing.cacheName, place: framing.place) { EmptyView() }
                .deckFace(position)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .leading) {
            LinearGradient(colors: [PublicColor.sidebarChamber.opacity(0.96), .clear],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: 200)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            LinearGradient(colors: [PublicColor.sidebarChamber.opacity(0.65), .clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 52)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottomLeading) {
            identity().deckFace(position).padding(.leading, 16).padding(.bottom, 16)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(position.map { "\($0 + 1) of \(count)" } ?? "")
        .deckPager(enabled: position != nil && count > 1, page: page)
        .background(PublicColor.sidebarChamber.opacity(surface == .glass ? 0.68 : 1))
        .crtGlass(radius: PublicRadius.well, depth: .hero)
        .overlay(alignment: .topTrailing) { action() }
        .clipShape(.rect(cornerRadius: PublicRadius.well))
        .drawerFrame()
    }
}

struct CodexRankStamp: View {
    let rank: Rarity

    var body: some View {
        Text(rank.rawValue)
            .publicText(PublicTextStyle(12, .black, color: rank == .s ? PublicColor.rankS : PublicColor.figureDim))
            .frame(width: 20, height: 20)
            .publicSurface(CodexSheetStyle.flat(PublicColor.lcdGlass.opacity(0.72), shape: .rounded(PublicRadius.indicator * 2)))
            .accessibilityLabel("\(rank.rawValue) rank")
    }
}

struct CodexSpecialtyChip: View {
    let specialty: Specialty

    var body: some View {
        HStack(spacing: 5) {
            CodexAssetIcon(url: CodexArtwork.icon(for: specialty), fallback: "·", size: 18)
            Text(specialty.rawValue).publicText(PublicTextStyle(12))
        }
        .padding(.leading, 4)
        .padding(.trailing, 9)
        .frame(minHeight: 26)
        .publicSurface(.drawerPill())
    }
}

struct CodexLevelTable: View {
    struct Bonus {
        let label: String
        let value: String?
    }

    let values: [Int: String]
    var selected: Int?
    var midpoint: Int?
    var core = false
    var dazeDisclosure = false
    var bonus: Bonus?

    @State private var expanded = false
    @State private var showsDaze = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let levels = values.keys.sorted()
        if let first = levels.first, let last = levels.last {
            let middle = selected.flatMap { levels.contains($0) ? $0 : nil } ?? midpoint ?? levels[levels.count / 2]
            let preview = Set([first, middle, last])
            let shownLevels = expanded ? levels : levels.filter(preview.contains)
            let columns = shownLevels.map { column($0) }
            var labels: [String] {
                var seen: Set<String> = []
                return columns.flatMap { $0.map(\.label) }.filter { seen.insert($0).inserted }
            }
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(labels.filter { !dazeDisclosure || showsDaze || !$0.localizedCaseInsensitiveContains("daze") }, id: \.self) { label in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(label).publicText(PublicTextStyle(13, .medium, color: PublicColor.figureDim))
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 6)], alignment: .leading, spacing: 8) {
                                ForEach(Array(zip(shownLevels, columns)), id: \.0) { level, lines in
                                    cell(lines.first { $0.label == label }?.value ?? "–", level: level)
                                }
                            }
                        }
                    }
                    if let bonus {
                        EndgameHairline().padding(.horizontal, 10)
                        HStack(spacing: 4) {
                            Text(bonus.label).publicText(PublicTextStyle(12, color: PublicColor.detail))
                            Spacer(minLength: 4)
                            if let value = bonus.value {
                                Text(value).publicText(PublicTextStyle(12, .bold, tabular: true, color: PublicColor.a1Green))
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(minHeight: 30)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .publicSurface(.instrumentWell())

                if dazeDisclosure, labels.contains(where: { $0.localizedCaseInsensitiveContains("daze") }) {
                    toggle(showsDaze ? "Hide Daze" : "Show Daze", expanded: showsDaze) { showsDaze.toggle() }
                }
                if levels.count > shownLevels.count || expanded {
                    toggle(expanded ? "Show fewer levels" : "All \(levels.count) levels", expanded: expanded) { expanded.toggle() }
                }
            }
        }
    }

    private func cell(_ value: String, level: Int) -> some View {
        let lit = selected == level
        return VStack(alignment: .leading, spacing: 3) {
            Text(core ? (level == 1 ? "Base" : "Core \(BuildFormat.core(level))") : "Lv \(level)")
                .publicText(BuildStyle.small, color: lit ? PublicColor.a1Green : PublicColor.detail)
            Text(value)
                .publicText(PublicTextStyle(14, .semibold, tabular: true), color: lit ? PublicColor.a1Green : PublicColor.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(lit ? .isSelected : [])
    }

    private func column(_ level: Int) -> [(label: String, value: String)] {
        (values[level] ?? "").split(separator: "\n").compactMap { line in
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, let label = parts.first, let value = parts.last else { return nil }
            return (label.trimmingCharacters(in: .whitespaces), value.trimmingCharacters(in: .whitespaces))
        }
    }

    private func toggle(_ label: String, expanded: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(PublicMotion.reducedToFade(PublicMotion.tabSnap, reduceMotion), action)
        } label: {
            HStack(spacing: 6) {
                Text(label)
                StationDisclosure(expanded: expanded)
            }
            .publicText(PublicTextStyle(14, .semibold, color: PublicColor.detail))
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(AgentsPressStyle())
        .sensoryFeedback(PublicHaptics.selection, trigger: expanded)
    }
}
