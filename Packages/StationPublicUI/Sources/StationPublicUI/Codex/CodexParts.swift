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
