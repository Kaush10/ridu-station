import StationDesignKit
import SwiftUI

struct DeckCardView: View {
    let card: DeckCard
    let kind: DeckKind
    let column: Int
    let top: CGFloat
    var isSelected = false
    let toLedger: Bool

    @Environment(\.deckProgress) private var progress
    @State private var tileName = CGRect.zero
    @State private var rowName = CGRect.zero

    var body: some View {
        let p = progress
        let travels = p > 0 && p < 1
        let geometry = DeckCardGeometry(column: column, top: top, rowHeight: kind.rowHeight)
        DeckCardLayout(progress: p, geometry: geometry, tileName: tileName, rowName: rowName) {
            if p > 0 {
                DeckRow(card: card, kind: kind, isSelected: isSelected, showsArt: false, showsName: !travels) {
                    rowName = $0
                }
                .opacity(DeckMorph.shown(p, arriving: toLedger))
                .layoutValue(key: DeckPieceKey.self, value: .row)
                .transition(.identity)
            }
            well(p).layoutValue(key: DeckPieceKey.self, value: .well)
            if p < 1 {
                // A container of its own: glass inside a shared one ignores the opacity set on it.
                GlassEffectContainer {
                    DeckTile(card: card, isSelected: isSelected, showsArt: false, showsName: !travels) { tileName = $0 }
                }
                .opacity(DeckMorph.shown(1 - p, arriving: !toLedger))
                .layoutValue(key: DeckPieceKey.self, value: .tile)
                .transition(.identity)
            }
            if travels {
                let turn = DeckMorph.middle(p)
                DeckTileName(card: card, isSelected: isSelected).opacity(1 - turn)
                    .layoutValue(key: DeckPieceKey.self, value: .tileName)
                    .transition(.identity)
                DeckRowName(card: card, kind: kind).opacity(turn)
                    .layoutValue(key: DeckPieceKey.self, value: .rowName)
                    .transition(.identity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.accessibilityLabel)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func well(_ p: Double) -> some View {
        DeckArtView(card: card, base: DeckRow.base(card))
            .saturation(card.isComing ? p : 1)
            .opacity(card.isComing ? GlassTileMetric.comingArt + (1 - GlassTileMetric.comingArt) * p : 1)
            .allowsHitTesting(false)
    }
}

enum DeckPiece {
    case well, tile, row, tileName, rowName
}

nonisolated struct DeckPieceKey: LayoutValueKey {
    static let defaultValue = DeckPiece.well
}

nonisolated struct DeckCardGeometry {
    let column: Int
    let top: CGFloat
    let rowHeight: CGFloat

    func cell(width: CGFloat) -> CGRect {
        let side = (width - 2 * DeckBand.gutter - 2 * DeckBand.gap) / 3
        return CGRect(x: DeckBand.gutter + CGFloat(column) * (side + DeckBand.gap), y: top,
                      width: side, height: GlassTileMetric.height)
    }

    func row(width: CGFloat) -> CGRect {
        CGRect(x: 0, y: CGFloat(column) * rowHeight, width: width, height: rowHeight)
    }

    func frame(width: CGFloat, progress: Double) -> CGRect {
        DeckMorph.lerp(cell(width: width), row(width: width), progress)
    }

    static func bandWidth(itemWidth: CGFloat, progress: Double) -> CGFloat {
        let p = CGFloat(progress)
        let inset = 2 * DeckBand.gutter + 2 * DeckBand.gap
        return (3 * itemWidth + inset * (1 - p)) / (1 + 2 * p)
    }
}

nonisolated struct DeckCardLayout: Layout {
    let progress: Double
    let geometry: DeckCardGeometry
    let tileName: CGRect
    let rowName: CGRect

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = DeckCardGeometry.bandWidth(itemWidth: bounds.width, progress: progress)
        let frame = geometry.frame(width: width, progress: progress)
        let shift = CGPoint(x: bounds.minX - frame.minX, y: bounds.minY - frame.minY)
        let cell = geometry.cell(width: width).offsetBy(dx: shift.x, dy: shift.y)
        let row = geometry.row(width: width).offsetBy(dx: shift.x, dy: shift.y)
        let avatar = CGRect(x: row.minX + DeckBand.gutter, y: row.midY - DeckMorph.avatar / 2,
                            width: DeckMorph.avatar, height: DeckMorph.avatar)
        let name = DeckMorph.lerp(cell.origin + tileName.origin, row.origin + rowName.origin, progress)
        for subview in subviews {
            switch subview[DeckPieceKey.self] {
            case .well: place(subview, DeckMorph.lerp(cell, avatar, progress))
            case .tile: place(subview, cell)
            case .row: place(subview, row)
            case .tileName: place(subview, CGRect(origin: name, size: tileName.size))
            case .rowName: place(subview, CGRect(origin: name, size: rowName.size))
            }
        }
    }

    private func place(_ subview: LayoutSubview, _ rect: CGRect) {
        subview.place(at: rect.origin, proposal: ProposedViewSize(rect.size))
    }
}

nonisolated struct DeckBand: Layout {
    static let gutter: CGFloat = 16
    static let gap: CGFloat = 8
    static let lead: CGFloat = 12
    static let trail: CGFloat = 20

    let top: CGFloat
    let rowHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let height = subviews.indices.map { column in
            let p = CGFloat(subviews[column][DeckProgressKey.self])
            let card = top + GlassTileMetric.height + DeckBand.trail
            let rows = CGFloat(column + 1) * rowHeight
            return card + (rows - card) * p
        }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (column, subview) in subviews.enumerated() {
            let geometry = DeckCardGeometry(column: column, top: top, rowHeight: rowHeight)
            let frame = geometry.frame(width: bounds.width, progress: subview[DeckProgressKey.self])
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }
}

nonisolated private extension CGPoint {
    static func + (lhs: CGPoint, rhs: CGPoint) -> CGPoint { CGPoint(x: lhs.x + rhs.x, y: lhs.y + rhs.y) }
}
