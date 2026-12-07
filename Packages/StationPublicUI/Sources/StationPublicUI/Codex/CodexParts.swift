import StationCore
import StationDesignKit
import SwiftUI

struct CodexMenuLabel: View {
    let title: String
    var style = CodexStyle.bodyStrong
    var chevron = CodexStyle.detail

    var body: some View {
        HStack(spacing: 6) {
            Text(title).publicText(style).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down")
                .publicText(chevron)
                .accessibilityHidden(true)
        }
        .frame(minHeight: PublicMetric.tap)
        .contentShape(.rect)
    }
}

/// A card in the Codex grid: full-bleed art under a CRT sheen with the name on it, then a footer of chips.
struct CodexGridCard<Art: View, Footer: View>: View {
    let name: String
    let tint: Color
    var isAdversity = false
    let open: () -> Void
    @ViewBuilder let art: Art
    @ViewBuilder let footer: Footer

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .bottomLeading) {
                    EllipticalGradient(colors: [tint.opacity(0.5), tint.opacity(0.14), CodexStyle.artFloor],
                                       center: UnitPoint(x: 0.26, y: 0.7), startRadiusFraction: 0, endRadiusFraction: 0.8)
                    art
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                    LinearGradient(colors: [CodexStyle.scrim.opacity(0), CodexStyle.scrim], startPoint: .top, endPoint: .bottom)
                        .frame(height: 76)
                    Color.clear.publicSurface(CodexStyle.artSheen)
                    Text(name)
                        .publicText(CodexStyle.gridName)
                        .publicLineLimit(2)
                        .multilineTextAlignment(.leading)
                        .publicGlow(CodexStyle.nameShade, radius: 1.5, y: 1)
                        .padding(EdgeInsets(top: 0, leading: 12, bottom: 9, trailing: 10))
                }
                .frame(height: CodexStyle.artHeight)
                .overlay(alignment: .topTrailing) {
                    if isAdversity { CodexAdversityBadge().padding(8) }
                }
                .clipped()

                footer
                    .padding(EdgeInsets(top: 10, leading: 10, bottom: 11, trailing: 10))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .clipShape(.rect(cornerRadius: PublicRadius.tile, style: .continuous))
            .publicSurface(CodexStyle.gridCard)
            .contentShape(.rect(cornerRadius: PublicRadius.tile, style: .continuous))
        }
        .buttonStyle(EndgamePressStyle())
    }
}

/// A boss's weakness (green), resistance (red), or `All RES 0%` (neutral) on a Codex card.
struct CodexResChip: View {
    let chip: CodexBoard.ResChip?

    var body: some View {
        let showsGlyph = chip.map { $0.attribute != .wind } ?? false
        HStack(spacing: 4) {
            if let chip, showsGlyph {
                EndgameAttributeGlyph(attribute: chip.attribute, size: 14)
            }
            Text(label)
                .publicText(CodexStyle.resChip, color: ink)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(EdgeInsets(top: 3, leading: showsGlyph ? 4 : 7, bottom: 3, trailing: 7))
        .background(ground, in: .rect(cornerRadius: CodexStyle.chipRadius))
        .overlay {
            if let edge {
                RoundedRectangle(cornerRadius: CodexStyle.chipRadius).strokeBorder(edge, lineWidth: 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var label: String {
        guard let chip else { return "All RES 0%" }
        let value = CodexFormat.percent(Double(chip.percent))
        return chip.attribute == .wind ? "Wind \(value)" : value
    }

    private var ink: Color {
        guard let chip else { return PublicColor.detail }
        return chip.percent < 0 ? CodexStyle.weakInk : CodexStyle.resistInk
    }

    private var ground: Color {
        guard let chip else { return CodexStyle.neutralGround }
        return chip.percent < 0 ? CodexStyle.weakGround : CodexStyle.resistGround
    }

    private var edge: Color? {
        chip.map { $0.percent < 0 ? CodexStyle.weakEdge : CodexStyle.resistEdge }
    }

    private var accessibilityText: String {
        guard let chip else { return "All resistances 0%" }
        let role = chip.percent < 0 ? "Weak to" : "Resists"
        return "\(role) \(chip.attribute.rawValue), \(CodexFormat.percent(Double(chip.percent)))"
    }
}

struct CodexAttributePill: View {
    enum Role {
        case weak, resist, neutral
    }

    let attribute: Attribute
    let role: Role

    var body: some View {
        let prefix = switch role {
        case .weak: "Weak · "
        case .resist: "RES · "
        case .neutral: ""
        }
        HStack(spacing: 4) {
            if attribute != .wind {
                EndgameAttributeGlyph(attribute: attribute, size: 12)
            }
            Text("\(prefix)\(attribute.rawValue)")
                .publicText(attribute == .wind ? CodexStyle.windPill : CodexStyle.chip,
                            color: role == .resist ? PublicColor.down : attribute == .wind ? Attribute.wind.tint : PublicColor.figureDim)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(EdgeInsets(top: 3, leading: attribute == .wind ? 8 : 5, bottom: 3, trailing: 8))
        .background(EndgameStyle.tagGround, in: .rect(cornerRadius: 6))
    }
}

struct CodexAllResZeroPill: View {
    var body: some View {
        Text("All RES 0%")
            .publicText(CodexStyle.chipMuted)
            .lineLimit(1)
            .fixedSize()
            .padding(EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8))
            .background(EndgameStyle.tagGround, in: .rect(cornerRadius: 6))
    }
}

struct CodexAdversityBadge: View {
    var body: some View {
        Text("ADVERSITY")
            .publicText(CodexStyle.adversity)
            .lineLimit(1)
            .fixedSize()
            .padding(EdgeInsets(top: 3, leading: 7, bottom: 3, trailing: 7))
            .background { CodexStyle.lcdWell.equatable() }
    }
}

struct CodexBadgeChip: View {
    let label: String
    var color: Color = PublicColor.figureDim

    var body: some View {
        Text(label)
            .publicText(CodexStyle.chip, color: color)
            .lineLimit(1)
            .fixedSize()
            .padding(EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8))
            .background(EndgameStyle.tagGround, in: .rect(cornerRadius: 6))
    }
}

struct StructuredMechanicCard: View {
    let kicker: String
    let title: String?
    let signalText: String?
    let mechanic: StructuredMechanic
    var initiallyExpanded = false
    @State private var showsExact: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(kicker: String, title: String? = nil, signalText: String? = nil, mechanic: StructuredMechanic,
         initiallyExpanded: Bool = false) {
        self.kicker = kicker
        self.title = title
        self.signalText = signalText
        self.mechanic = mechanic
        self.initiallyExpanded = initiallyExpanded
        self._showsExact = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(kicker.uppercased()).publicText(CodexStyle.kicker)
                    Spacer(minLength: 8)
                    if let signalText, !signalText.isEmpty {
                        Text(signalText).publicText(CodexStyle.muted).lineLimit(1)
                    }
                }
                if let title, !title.isEmpty {
                    Text(title).publicText(CodexStyle.cardTitle)
                }
            }

            summaryBlock

            if !mechanic.paragraphs.isEmpty {
                EndgameHairline()
                Button {
                    withAnimation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion)) {
                        showsExact.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("Exact wording").publicText(CodexStyle.detail, color: PublicColor.figureDim)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .publicText(CodexStyle.muted)
                            .rotationEffect(.degrees(showsExact ? 90 : 0))
                    }
                    .frame(minHeight: 30)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)

                if showsExact {
                    StructuredMechanicVerbatim(mechanic: mechanic)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .publicSurface(CodexStyle.searchWell)
                        .transition(.opacity)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
    }

    @ViewBuilder private var summaryBlock: some View {
        switch mechanic.summary {
        case .triggerAndPayoff(let trigger, let payoff):
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 8) {
                    Text("TRIGGER")
                        .publicText(CodexStyle.kicker, color: PublicColor.amber)
                        .frame(width: 58, alignment: .leading)
                        .padding(.top, 2)
                    Text(trigger)
                        .publicText(CodexStyle.bodyStrong)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(alignment: .top, spacing: 8) {
                    Text("PAYOFF")
                        .publicText(CodexStyle.kicker, color: PublicColor.up)
                        .frame(width: 58, alignment: .leading)
                        .padding(.top, 2)
                    Text(payoff)
                        .publicText(CodexStyle.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .publicSurface(CodexStyle.searchWell)
        case .body(let text):
            if !text.isEmpty {
                StructuredMechanicVerbatim(mechanic: mechanic, maxParagraphs: 1)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .publicSurface(CodexStyle.searchWell)
            }
        }
    }
}

struct StructuredMechanicVerbatim: View {
    let mechanic: StructuredMechanic
    var maxParagraphs: Int?

    var body: some View {
        let paragraphs = maxParagraphs.map { Array(mechanic.paragraphs.prefix($0)) } ?? mechanic.paragraphs
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                Self.rendered(paragraph)
                    .publicText(CodexStyle.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    static func rendered(_ paragraph: StructuredMechanic.Paragraph) -> Text {
        paragraph.spans.reduce(Text("")) { combined, span in
            let piece: Text = if span.style == .highlighted {
                Text(span.text).foregroundStyle(PublicColor.text).fontWeight(.semibold)
            } else {
                Text(span.text)
            }
            return Text("\(combined)\(piece)")
        }
    }
}

struct BossResistanceFaderRow: View {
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

struct BossStunWindowCard: View {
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
            .publicSurface(CodexStyle.searchWell)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
        .accessibilityElement(children: .combine)
    }
}

struct BossEmptyRunsLCD: View {
    var body: some View {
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
    }
}
