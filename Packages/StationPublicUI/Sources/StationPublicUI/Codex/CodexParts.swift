import StationCore
import StationDesignKit
import SwiftUI

struct CompanionSheet<Content: View, Trailing: View>: View {
    let title: String
    let offlineSavedAt: Date?
    let timeZone: TimeZone
    @ViewBuilder let content: Content
    @ViewBuilder let trailing: Trailing
    @Environment(\.dismiss) private var dismiss

    init(_ title: String, offlineSavedAt: Date?, timeZone: TimeZone = .current,
         @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.offlineSavedAt = offlineSavedAt
        self.timeZone = timeZone
        self.content = content()
        self.trailing = trailing()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    content
                }
                .padding(EdgeInsets(top: 6, leading: PublicMetric.gutter, bottom: 24, trailing: PublicMetric.gutter))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle(offlineSavedAt == nil ? title : "")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
                if let savedAt = offlineSavedAt {
                    ToolbarItem(placement: .principal) {
                        OfflineNavStatusWindow(savedAt: savedAt, timeZone: timeZone)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
                if Trailing.self != EmptyView.self {
                    ToolbarItem(placement: .primaryAction) { trailing }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground {
            PublicSurface(shape: .rounded(0), paints: [PublicSurface.sheetGround], shadows: []).equatable()
        }
        .preferredColorScheme(.dark)
    }
}

extension CompanionSheet where Trailing == EmptyView {
    init(_ title: String, offlineSavedAt: Date?, timeZone: TimeZone = .current, @ViewBuilder content: () -> Content) {
        self.init(title, offlineSavedAt: offlineSavedAt, timeZone: timeZone, content: content, trailing: { EmptyView() })
    }
}

struct OfflineNavStatusWindow: View {
    let savedAt: Date
    let timeZone: TimeZone

    var body: some View {
        let stamp = CodexFormat.savedTime(savedAt, timeZone: timeZone)
        HStack(spacing: 6) {
            Circle()
                .fill(PublicColor.amber)
                .frame(width: 6, height: 6)
                .shadow(color: PublicColor.amber.opacity(0.6), radius: 3)
            Text("Offline · showing codex saved \(stamp)")
                .publicText(CodexStyle.offlineWindow)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background { CodexStyle.lcdWell.equatable() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Offline, showing codex saved \(stamp)")
        .accessibilityIdentifier("companion.offline.status")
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
                        .background { CodexStyle.searchWell.equatable() }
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
            .background { CodexStyle.searchWell.equatable() }
        case .body(let text):
            if !text.isEmpty {
                StructuredMechanicVerbatim(mechanic: mechanic, maxParagraphs: 1)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { CodexStyle.searchWell.equatable() }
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

struct CodexFlow: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if let last = rows.last, last.width + spacing + size.width <= width {
                rows[rows.count - 1] = (last.indices + [index], last.width + spacing + size.width, max(last.height, size.height))
            } else {
                rows.append(([index], size.width, size.height))
            }
        }
        return rows
    }
}
