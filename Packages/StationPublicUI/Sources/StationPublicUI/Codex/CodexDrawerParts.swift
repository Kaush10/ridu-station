import StationCore
import StationDesignKit
import SwiftUI

enum CodexSheetStyle {
    static let drawerGround = Color(rgba: 0x2C2E34FF)
    static let kicker = PublicTextStyle(10, tracking: 0.08, color: PublicColor.muted)
    static let title = PublicTextStyle(24, .heavy, tracking: -0.01)
    static let cardTitle = PublicTextStyle(20, .bold)
    static let prose = PublicTextStyle(15, color: PublicColor.figureDim)
    static let cardRadius: CGFloat = 24
    static let litGreen = PublicColor.a1Green
    static let face = flat(PublicColor.bezel, shape: .capsule)

    static func flat(_ ink: Color, shape: PublicShape) -> PublicSurface {
        PublicSurface(shape: shape, paints: [.solid(ink)], shadows: [])
    }

    static func savedReference(_ date: Date, region: ServerRegion) -> String {
        let stamp = CachedFormatters.shared.date(date, format: "EEE d MMM, HH:mm",
                                                 locale: Locale(identifier: "en_US_POSIX"), timeZone: region.timeZone)
        return "Saved reference · \(stamp)"
    }
}

extension View {
    func codexCard(padding: CGFloat = 16, opacity: Double = 1) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .publicSurface(CodexSheetStyle.flat(PublicColor.recess.opacity(opacity), shape: .rounded(CodexSheetStyle.cardRadius)))
    }
}

struct CodexOfflinePill: View {
    private let reference: String?

    init(reference: String? = nil) {
        self.reference = reference
    }

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(PublicColor.amber)
                .frame(width: 7, height: 7)
                .publicCastShadow(PublicColor.amber.opacity(0.7), radius: 3, shape: .capsule)
            Text("Offline").publicText(PublicTextStyle(13, .semibold, maxScale: 1.15))
            if let reference {
                Text("·").publicText(PublicTextStyle(13, color: PublicColor.muted, maxScale: 1.15))
                Text(reference)
                    .publicText(PublicTextStyle(13, tabular: true, color: PublicColor.detail, maxScale: 1.15))
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 12)
        .frame(minHeight: 22)
        .publicSurface(.drawerPill())
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reference.map { "Offline, \($0)" } ?? "Offline")
        .accessibilityIdentifier("companion.offline.status")
    }
}

struct CodexAssetIcon: View {
    let url: URL?
    let fallback: String
    let size: CGFloat

    var body: some View {
        PublicRemoteImage(url, fit: true) {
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
    var style = CodexSheetStyle.prose

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                let text = rendered(paragraph)
                    .publicText(style)
                    .lineSpacing(style.size >= 15 ? 4 : 2)
                    .fixedSize(horizontal: false, vertical: true)
                if rollValues {
                    text.publicRoll(paragraph.spans.filter { $0.kind == .variable }.map(\.text))
                } else {
                    text
                }
            }
        }
    }

    private func rendered(_ paragraph: StructuredMechanic.Paragraph) -> Text {
        paragraph.spans.reduce(Text("")) { line, span in
            let segment = Text(span.text)
            let styled: Text = switch span.kind {
            case .keyword: segment.fontWeight(.semibold)
            case .variable where litVariables: segment.fontWeight(.semibold).foregroundStyle(CodexSheetStyle.litGreen)
            default: segment
            }
            return Text("\(line)\(styled)")
        }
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
                    withAnimation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text(expanded ? "Show less" : "\(count) more \(unit)\(count == 1 ? "" : "s")")
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    }
                    .publicText(PublicTextStyle(13, .semibold, color: PublicColor.figureDim))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            if expanded {
                CodexProse(paragraphs: paragraphs)
                if let closingQuote {
                    Text(closingQuote)
                        .publicText(PublicTextStyle(15, italic: true, color: PublicColor.figureDim))
                    if let attribution { Text("—\(attribution)").publicText(CodexStyle.muted) }
                }
            }
        }
        .codexCard()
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

struct CodexUnreadCard: View {
    let heading: String
    let subject: String
    let loading: Bool
    let offline: Bool
    var retry: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(heading).publicText(CodexSheetStyle.kicker)
                Spacer(minLength: 4)
                if loading { Text("Loading \(subject)…").publicText(CodexStyle.muted) }
            }
            if loading {
                CodexLoadingRows()
            } else {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(offline ? "LOADS WHEN YOU’RE BACK ONLINE" : "NOTHING SAVED YET")
                            .publicText(CodexSheetStyle.kicker)
                        Text(offline ? "Offline · no saved \(subject)" : "\(subject.prefix(1).uppercased())\(subject.dropFirst()) unavailable")
                            .publicText(CodexStyle.detail)
                    }
                    Spacer(minLength: 0)
                    if let retry, !offline {
                        MetalKey("Retry", compact: true, action: retry)
                            .accessibilityLabel("Retry loading \(subject)")
                    }
                }
            }
        }
        .codexCard()
    }
}

struct CodexCatalogHero<Identity: View, Action: View>: View {
    let art: URL?
    let artSize: CGSize
    let artOffset: CGSize
    var agentFraming: AgentsOnDeckArtFraming? = nil
    let position: Int?
    let count: Int
    let page: (Int) -> Void
    @ViewBuilder let identity: () -> Identity
    @ViewBuilder let action: () -> Action

    var body: some View {
        PublicColor.sidebarChamber
        .frame(height: 232)
        .overlay(alignment: .topLeading) {
            portrait.accessibilityHidden(true)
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
        .crtGlass(radius: PublicRadius.well, depth: .hero)
        .overlay(alignment: .bottomLeading) {
            identity().padding(.leading, 16).padding(.bottom, 16)
        }
        .overlay(alignment: .top) {
            HStack(alignment: .top, spacing: 0) {
                if let position {
                    pageButton(-1, at: position)
                    Text(String(format: "%02d / %02d", position + 1, count))
                        .publicText(PublicTextStyle(12, .medium, tracking: 0.08, tabular: true, color: PublicColor.onAirPhosphor))
                        .publicGlow(PublicColor.onAirGlow, radius: 3)
                        .frame(height: 44)
                    pageButton(1, at: position)
                }
                Spacer(minLength: 0)
                action()
            }
        }
        .clipShape(.rect(cornerRadius: PublicRadius.well))
        .padding(6)
        .background(PublicColor.bezel, in: .rect(cornerRadius: PublicRadius.drawerGroup))
        .padding(.trailing, 12)
        .background(alignment: .trailing) {
            if let position, position + 1 < count {
                RoundedRectangle(cornerRadius: PublicRadius.drawerTile)
                    .fill(PublicColor.sidebarGround.opacity(0.7))
                    .frame(width: 60, height: 220)
            }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
            guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
            page(drag.translation.width < 0 ? 1 : -1)
        })
    }

    @ViewBuilder
    private var portrait: some View {
        if let agentFraming, art != nil {
            PublicFramedImage(art, framing: agentFraming.cacheName) {
                agentFraming.place(image: $0, frame: $1)
            } placeholder: {
                EmptyView()
            }
        } else {
            Color.clear.overlay(alignment: .topTrailing) {
                PublicRemoteImage(art, fit: true)
                    .frame(width: artSize.width, height: artSize.height)
                    .offset(artOffset)
            }
        }
    }

    private func pageButton(_ direction: Int, at position: Int) -> some View {
        Button {
            page(direction)
        } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .publicText(PublicTextStyle(11, .semibold, color: PublicColor.onAirPhosphor))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!(0..<count).contains(position + direction))
        .accessibilityLabel(direction < 0 ? "Previous" : "Next")
    }
}

struct CodexRankStamp: View {
    let rank: Rarity

    var body: some View {
        Text(rank.rawValue)
            .publicText(PublicTextStyle(12, .black, color: rank == .s ? PublicColor.rankS : PublicColor.figureDim))
            .frame(width: 20, height: 20)
            .background(PublicColor.lcdGlass.opacity(0.72), in: .rect(cornerRadius: PublicRadius.indicator * 2))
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
        .background(PublicColor.bezel, in: Capsule())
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
            let shownLevels = expanded || core ? levels : Array(Set([first, middle, last].filter(levels.contains))).sorted()
            let columns = shownLevels.map { column($0) }
            var labels: [String] {
                var seen: Set<String> = []
                return columns.flatMap { $0.map(\.label) }.filter { seen.insert($0).inserted }
            }
            VStack(alignment: .leading, spacing: 8) {
                VStack(spacing: 0) {
                    ScrollView(.horizontal) {
                        Grid(alignment: .trailing, horizontalSpacing: 0, verticalSpacing: 0) {
                            GridRow {
                                Text(core ? "BY CORE KEY" : "BY SKILL LEVEL")
                                    .publicText(PublicTextStyle(9, tracking: 0.08, color: PublicColor.faint))
                                    .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
                                ForEach(shownLevels, id: \.self) { level in
                                    cell(core ? BuildFormat.core(level) : "Lv \(level)", level: level, header: true)
                                }
                            }
                            ForEach(labels.filter { !dazeDisclosure || showsDaze || !$0.localizedCaseInsensitiveContains("daze") }, id: \.self) { label in
                                EndgameHairline()
                                GridRow {
                                    Text(label).publicText(PublicTextStyle(12, color: PublicColor.detail))
                                        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                                    ForEach(Array(zip(shownLevels, columns)), id: \.0) { level, lines in
                                        cell(lines.first { $0.label == label }?.value ?? "–", level: level, header: false)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in
                            max(width, CGFloat(shownLevels.count) * (core ? 31 : 56) + (core ? 100 : 108))
                        }
                    }
                    .scrollIndicators(.hidden)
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
                .padding(.vertical, 6)
                .background(PublicColor.sidebarChamber, in: .rect(cornerRadius: PublicRadius.instrument))

                if dazeDisclosure, labels.contains(where: { $0.localizedCaseInsensitiveContains("daze") }) {
                    toggle(showsDaze ? "Hide Daze" : "Show Daze", expanded: showsDaze) { showsDaze.toggle() }
                }
                if !core, levels.count > 3 {
                    toggle(expanded ? "Show fewer levels" : "All \(levels.count) levels", expanded: expanded) { expanded.toggle() }
                }
            }
        }
    }

    private func cell(_ value: String, level: Int, header: Bool) -> some View {
        let lit = selected == level
        return Text(value)
            .publicText(PublicTextStyle(header ? 10 : 12, lit ? .bold : .regular, tabular: true,
                                       color: lit ? PublicColor.a1Green : PublicColor.muted))
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .frame(width: core ? 31 : 56, alignment: .trailing)
            .frame(minHeight: header ? 26 : 34)
            .background(lit ? PublicColor.a1Green.opacity(0.08) : .clear)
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
            withAnimation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion), action)
        } label: {
            HStack(spacing: 6) {
                Text(label)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
            }
            .publicText(PublicTextStyle(14, .semibold, color: PublicColor.detail))
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
