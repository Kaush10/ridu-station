import StationDesignKit
import SwiftUI

/// Holds resting title frames outside SwiftUI `@State` so entering cells during gallery or ledger scroll never trigger
/// a redundant second body and layout pass while `travels == false`.
@MainActor final class DeckCardNameFrames {
    var tile = CGRect.zero
    var row = CGRect.zero
}

struct DeckCardView: View {
    let card: DeckCard
    let kind: DeckKind
    let column: Int
    let top: CGFloat
    var isSelected = false
    let toLedger: Bool

    @Environment(\.deckProgress) private var progress
    @Environment(\.deckCell) private var cell
    @State private var nameFrames = DeckCardNameFrames()
    @State private var morphNameRevision = 0

    var body: some View {
        let p = progress
        let travels = p > 0 && p < 1
        let _ = travels ? morphNameRevision : 0
        let geometry = DeckCardGeometry(column: column, top: top, rowHeight: kind.rowHeight, cellBox: cell)
        DeckCardLayout(progress: p, geometry: geometry, tileName: nameFrames.tile, rowName: nameFrames.row) {
            if p > 0 {
                DeckRow(card: card, kind: kind, isSelected: isSelected, showsArt: false, showsName: !travels) { rect in
                    if nameFrames.row != rect {
                        nameFrames.row = rect
                        if travels { morphNameRevision &+= 1 }
                    }
                }
                .opacity(DeckMorph.shown(p, arriving: toLedger))
                .layoutValue(key: DeckPieceKey.self, value: .row)
                .transition(.identity)
            }
            well(p).layoutValue(key: DeckPieceKey.self, value: .well)
            if p < 1 {
                // A container of its own: glass inside a shared one ignores the opacity set on it.
                GlassEffectContainer {
                    DeckTile(card: card, isSelected: isSelected, showsArt: false, showsName: !travels) { rect in
                        if nameFrames.tile != rect {
                            nameFrames.tile = rect
                            if travels { morphNameRevision &+= 1 }
                        }
                    }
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
    var cellBox = DeckCell.grid

    func cell(width: CGFloat) -> CGRect {
        let side = cellBox.width ?? Self.sharedWidth(width, columns: cellBox.columns)
        return CGRect(x: DeckBand.gutter + CGFloat(column) * (side + DeckBand.gap), y: top,
                      width: side, height: cellBox.height)
    }

    static func sharedWidth(_ width: CGFloat, columns: Int) -> CGFloat {
        let n = CGFloat(columns)
        return (width - 2 * DeckBand.gutter - (n - 1) * DeckBand.gap) / n
    }

    func row(width: CGFloat) -> CGRect {
        CGRect(x: 0, y: CGFloat(column) * rowHeight, width: width, height: rowHeight)
    }

    func frame(width: CGFloat, progress: Double) -> CGRect {
        DeckMorph.lerp(cell(width: width), row(width: width), progress)
    }

    func bandWidth(itemWidth: CGFloat, progress: Double) -> CGFloat {
        let p = CGFloat(progress)
        if let fixed = cellBox.width { return p > 0 ? (itemWidth - fixed * (1 - p)) / p : itemWidth }
        let n = CGFloat(cellBox.columns)
        let inset = 2 * DeckBand.gutter + (n - 1) * DeckBand.gap
        return (n * itemWidth + inset * (1 - p)) / (1 + (n - 1) * p)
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
        let width = geometry.bandWidth(itemWidth: bounds.width, progress: progress)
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
    static let lead: CGFloat = 4
    static let trail: CGFloat = 20

    let top: CGFloat
    var trail = DeckBand.trail
    let rowHeight: CGFloat
    var cell = DeckCell.grid
    var pageWidth: CGFloat?

    private var margin: CGFloat { pageWidth == nil ? 0 : DeckBand.gutter }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let page = pageWidth ?? proposal.replacingUnspecifiedDimensions().width
        var width: CGFloat = pageWidth == nil ? page : 0
        let height = subviews.indices.map { column in
            let p = CGFloat(subviews[column][DeckProgressKey.self])
            if pageWidth != nil {
                let frame = geometry(column).frame(width: page, progress: Double(p))
                width = max(width, frame.maxX - margin + DeckBand.gutter * (1 - p))
            }
            let card = top + cell.height + trail
            let rows = CGFloat(column + 1) * rowHeight
            return card + (rows - card) * p
        }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    private func geometry(_ column: Int) -> DeckCardGeometry {
        DeckCardGeometry(column: column, top: top, rowHeight: rowHeight, cellBox: cell)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let page = pageWidth ?? bounds.width
        for (column, subview) in subviews.enumerated() {
            let frame = geometry(column).frame(width: page, progress: subview[DeckProgressKey.self])
            subview.place(at: CGPoint(x: bounds.minX + frame.minX - margin, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }
}

nonisolated private extension CGPoint {
    static func + (lhs: CGPoint, rhs: CGPoint) -> CGPoint { CGPoint(x: lhs.x + rhs.x, y: lhs.y + rhs.y) }
}
