import StationDesignKit
import SwiftUI

/// The drawer's 370 × 43 dailies row: the Engagement bar, then Scratch over Video Store.
struct TodayEngagementRow: View {
    static let height: CGFloat = 43

    let engagement: TodayBoard.Engagement
    /// True while the medium drawer shows the row. The day's first rise plays only then.
    let isShown: Bool

    var body: some View {
        Color.clear.frame(height: Self.height)
    }
}
