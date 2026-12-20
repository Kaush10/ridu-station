import CoreGraphics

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
