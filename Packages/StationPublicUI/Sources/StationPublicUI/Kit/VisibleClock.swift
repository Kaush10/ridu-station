import StationDesignKit
import SwiftUI

struct VisibleClock<Schedule: TimelineSchedule, Content: View>: View {
    let schedule: Schedule
    let enabled: Bool
    let pausesWhileScrolling: Bool
    @ViewBuilder let content: () -> Content

    init(_ schedule: Schedule, enabled: Bool = true, pausesWhileScrolling: Bool = false,
         @ViewBuilder content: @escaping () -> Content) {
        self.schedule = schedule
        self.enabled = enabled
        self.pausesWhileScrolling = pausesWhileScrolling
        self.content = content
    }

    var body: some View {
        VisibleActivity(respectsReduceMotion: false, pausesWhileScrolling: pausesWhileScrolling) { visible in
            if visible && enabled {
                TimelineView(schedule) { _ in content() }
            } else {
                content()
            }
        }
    }
}
