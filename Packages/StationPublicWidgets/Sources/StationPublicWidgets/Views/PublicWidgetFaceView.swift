import SwiftUI

public struct PublicWidgetFaceView: View {
    let kind: PublicWidgetKind
    let face: PublicWidgetFace
    let size: PublicWidgetSize

    public init(kind: PublicWidgetKind, face: PublicWidgetFace, size: PublicWidgetSize) {
        self.kind = kind
        self.face = face
        self.size = size
    }

    public var body: some View {
        switch (kind, size) {
        case (.battery, .small), (.battery, .medium), (.battery, .large):
            PublicBatteryWidgetView(face: face, size: size)
        case (.battery, _):
            PublicAccessoryView(face: face, content: .battery, size: size)
        case (.dailyWeekly, .circular), (.dailyWeekly, .rectangular), (.dailyWeekly, .inline):
            PublicAccessoryView(face: face, content: .dailyReset, size: size)
        case (.dailyWeekly, _):
            PublicDailyWeeklyWidgetView(face: face, size: size)
        case (.endgameEvents, .circular), (.endgameEvents, .rectangular), (.endgameEvents, .inline):
            PublicAccessoryView(face: face, content: .endgame, size: size)
        case (.endgameEvents, _):
            PublicEndgameEventsWidgetView(face: face, size: size)
        case (.doubleDrop, _):
            PublicAccessoryView(face: face, content: .doubleDrop, size: size)
        }
    }
}
