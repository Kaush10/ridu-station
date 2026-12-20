import SwiftUI

nonisolated extension CGSize {
    var isDrawableSize: Bool {
        width.isFinite && height.isFinite && width > 0 && height > 0
    }
}

nonisolated extension CGRect {
    var hasFiniteGeometry: Bool {
        !isNull && !isInfinite && origin.x.isFinite && origin.y.isFinite
            && size.width.isFinite && size.height.isFinite
            && (origin.x + size.width).isFinite && (origin.y + size.height).isFinite
    }

    // Check the stored dimensions before Core Graphics standardizes negative extents.
    var isDrawableRect: Bool { hasFiniteGeometry && size.width > 0 && size.height > 0 }
}

/// Wraps subviews onto horizontal rows, centering items vertically within each row.
public struct PublicFlowLayout: Layout {
    public var spacing: CGFloat
    public var lineSpacing: CGFloat

    public init(spacing: CGFloat = 6, lineSpacing: CGFloat? = nil) {
        self.spacing = spacing
        self.lineSpacing = lineSpacing ?? spacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        measuredSize(proposal: proposal, sizes: subviews.map { $0.sizeThatFits(.unspecified) })
    }

    func measuredSize(proposal: ProposedViewSize, sizes: [CGSize]) -> CGSize {
        let rows = Self.rows(fitting: sizes, in: proposal.width ?? .infinity, spacing: spacing)
        let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + Self.length(lineSpacing) * CGFloat(max(0, rows.count - 1))
        return CGSize(width: width, height: min(height, .greatestFiniteMagnitude))
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard bounds.hasFiniteGeometry else { return }
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let gap = Self.length(spacing)
        var y = bounds.minY
        for row in Self.rows(fitting: sizes, in: bounds.width, spacing: gap) {
            var x = bounds.minX
            for index in row.indices {
                let size = Self.itemSize(sizes[index])
                let top = y + (row.height - size.height) / 2
                guard x.isFinite, top.isFinite else { return }
                subviews[index].place(at: CGPoint(x: x, y: top), proposal: ProposedViewSize(size))
                x += size.width + gap
            }
            y += row.height + Self.length(lineSpacing)
        }
    }

    nonisolated private static func length(_ value: CGFloat) -> CGFloat {
        value.isFinite ? max(0, value) : 0
    }

    nonisolated private static func itemSize(_ size: CGSize) -> CGSize {
        CGSize(width: length(size.width), height: length(size.height))
    }

    nonisolated struct Row: Equatable, Sendable {
        var indices: [Int]
        var width: CGFloat
        var height: CGFloat
    }

    nonisolated static func rows(fitting sizes: [CGSize], in maxWidth: CGFloat, spacing: CGFloat) -> [Row] {
        let maxWidth = maxWidth.isNaN ? 0 : max(0, maxWidth)
        let spacing = length(spacing)
        var rows: [Row] = []
        for (index, raw) in sizes.enumerated() {
            let size = itemSize(raw)
            if let last = rows.indices.last {
                let width = rows[last].width + spacing + size.width
                if width.isFinite, width <= maxWidth {
                    rows[last].indices.append(index)
                    rows[last].width = width
                    rows[last].height = max(rows[last].height, size.height)
                    continue
                }
            }
            rows.append(Row(indices: [index], width: size.width, height: size.height))
        }
        return rows
    }
}
