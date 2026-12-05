import SwiftUI

/// Wraps subviews onto horizontal rows, centering items vertically within each row.
public struct PublicFlowLayout: Layout {
    public var spacing: CGFloat
    public var lineSpacing: CGFloat

    public init(spacing: CGFloat = 6, lineSpacing: CGFloat? = nil) {
        self.spacing = spacing
        self.lineSpacing = lineSpacing ?? spacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let rows = Self.rows(fitting: sizes, in: proposal.width ?? .infinity, spacing: spacing)
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var y = bounds.minY
        for row in Self.rows(fitting: sizes, in: bounds.width, spacing: spacing) {
            var x = bounds.minX
            for index in row.indices {
                let size = sizes[index]
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    nonisolated struct Row: Equatable, Sendable {
        var indices: [Int]
        var width: CGFloat
        var height: CGFloat
    }

    nonisolated static func rows(fitting sizes: [CGSize], in maxWidth: CGFloat, spacing: CGFloat) -> [Row] {
        var rows: [Row] = []
        for (index, size) in sizes.enumerated() {
            if let last = rows.last, last.width + spacing + size.width <= maxWidth {
                rows[rows.count - 1] = Row(indices: last.indices + [index],
                                           width: last.width + spacing + size.width,
                                           height: max(last.height, size.height))
            } else {
                rows.append(Row(indices: [index], width: size.width, height: size.height))
            }
        }
        return rows
    }
}
