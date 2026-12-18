import StationDesignKit
import SwiftUI

struct AgentsListSwitcher: View {
    let list: AgentsList
    let swap: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState(resetTransaction: Transaction(animation: PublicMotion.tabSnap)) private var drag: CGFloat?
    private let width: CGFloat = 74

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AgentsList.allCases, id: \.self) { item in
                Button {
                    if list != item { swap() }
                } label: {
                    RosterGlyph(list: item)
                        .fill(list == item ? PublicColor.white : PublicColor.glassPillInk, style: FillStyle(eoFill: true))
                        .frame(width: 26, height: 26)
                        .frame(width: width, height: PublicMetric.tap)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item == .agents ? "Agents" : "Bangboos")
                .accessibilityIdentifier("agents.switch.\(item.rawValue)")
                .accessibilityAddTraits(list == item ? .isSelected : [])
            }
        }
        .background(alignment: .leading) {
            Capsule()
                .fill(PublicColor.glassCellUnlit)
                .frame(width: width)
                .offset(x: drag ?? (list == .agents ? 0 : width))
        }
        .animation(PublicMotion.unlessReduced(PublicMotion.tabSnap, reduceMotion), value: list)
        .highPriorityGesture(DragGesture(minimumDistance: 6)
            .updating($drag) { value, offset, transaction in
                transaction.animation = nil
                if !reduceMotion { offset = min(width, max(0, value.location.x - width / 2)) }
            }
            .onEnded { value in
                let target: AgentsList = value.predictedEndLocation.x < width ? .agents : .bangboos
                if target != list { swap() }
            })
        .padding(4)
        .glassEffect(.station, in: .capsule)
        .sensoryFeedback(PublicHaptics.segment, trigger: list)
    }
}

/// Cut the visor, eyes and collar directly into the silhouettes so the glass shows through.
nonisolated private struct RosterGlyph: Shape {
    let list: AgentsList

    func path(in rect: CGRect) -> Path {
        var p = Path()
        switch list {
        case .agents:
            p.move(to: CGPoint(x: 2, y: 24))
            p.addLine(to: CGPoint(x: 3, y: 19))
            p.addLine(to: CGPoint(x: 9, y: 16))
            p.addLine(to: CGPoint(x: 7, y: 12))
            p.addLine(to: CGPoint(x: 5, y: 13))
            p.addQuadCurve(to: CGPoint(x: 7, y: 6), control: CGPoint(x: 5, y: 9))
            p.addLine(to: CGPoint(x: 5, y: 6))
            p.addQuadCurve(to: CGPoint(x: 16, y: 2), control: CGPoint(x: 10, y: 0))
            p.addLine(to: CGPoint(x: 20, y: 1))
            p.addLine(to: CGPoint(x: 19, y: 4))
            p.addQuadCurve(to: CGPoint(x: 21, y: 13), control: CGPoint(x: 22, y: 7))
            p.addLine(to: CGPoint(x: 19, y: 12))
            p.addLine(to: CGPoint(x: 17, y: 16))
            p.addLine(to: CGPoint(x: 23, y: 19))
            p.addLine(to: CGPoint(x: 24, y: 24))
            p.closeSubpath()
            p.move(to: CGPoint(x: 9, y: 17))
            p.addLine(to: CGPoint(x: 13, y: 19))
            p.addLine(to: CGPoint(x: 17, y: 17))
            p.addLine(to: CGPoint(x: 13, y: 23))
            p.closeSubpath()
        case .bangboos:
            p.move(to: CGPoint(x: 6, y: 10))
            p.addLine(to: CGPoint(x: 5, y: 2))
            p.addQuadCurve(to: CGPoint(x: 10, y: 2), control: CGPoint(x: 7, y: -1))
            p.addLine(to: CGPoint(x: 11, y: 9))
            p.addLine(to: CGPoint(x: 15, y: 9))
            p.addLine(to: CGPoint(x: 16, y: 2))
            p.addQuadCurve(to: CGPoint(x: 21, y: 2), control: CGPoint(x: 19, y: -1))
            p.addLine(to: CGPoint(x: 20, y: 10))
            p.addCurve(to: CGPoint(x: 13, y: 25), control1: CGPoint(x: 27, y: 15), control2: CGPoint(x: 26, y: 25))
            p.addCurve(to: CGPoint(x: 6, y: 10), control1: CGPoint(x: 0, y: 25), control2: CGPoint(x: -1, y: 15))
            p.closeSubpath()
            p.addRoundedRect(in: CGRect(x: 5, y: 13, width: 16, height: 9), cornerSize: CGSize(width: 4.5, height: 4.5))
            for x in [9, 15] {
                p.addRoundedRect(in: CGRect(x: x, y: 15, width: 2, height: 5), cornerSize: CGSize(width: 1, height: 1))
            }
        }
        return p.applying(CGAffineTransform(scaleX: rect.width / 26, y: rect.height / 26))
    }
}
