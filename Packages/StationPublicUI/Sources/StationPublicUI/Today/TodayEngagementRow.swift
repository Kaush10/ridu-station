import StationDesignKit
import SwiftUI

/// The drawer's 370 × 43 dailies row: the Engagement bar, then Scratch over Video Store.
struct TodayEngagementRow: View {
    static let height: CGFloat = 43

    let engagement: TodayBoard.Engagement
    /// True while the medium drawer shows the row. The day's first rise plays only then.
    let isShown: Bool

    @Environment(PublicStation.self) private var station: PublicStation?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// Nil until the bar first rises or settles here; until then it rests where the store left it.
    @State private var display: TodayEngagementDisplay?
    /// The value of the last rise. The store catches up to it as the rise starts, so the bar keeps its own.
    @State private var target: Int?
    @State private var reached = Array(repeating: 0, count: TodayBoard.Engagement.checkpointCount)
    @State private var finishes = 0

    private struct Cause: Equatable {
        let current: Int
        let isLive: Bool
    }

    private var shown: TodayEngagementDisplay {
        display ?? TodayEngagementDisplay(rest: engagement.lastSeen, of: engagement)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            TodayEngagementBar(display: shown, max: engagement.max, reached: reached, finishes: finishes)
            TodayEngagementChores(rows: TodayEngagementChore.rows(of: engagement))
        }
        .frame(height: Self.height, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TodayEngagementChore.label(of: engagement))
        .sensoryFeedback(PublicHaptics.engageCheckpoint, trigger: reached)
        .sensoryFeedback(PublicHaptics.success, trigger: finishes)
        .task(id: Cause(current: engagement.current, isLive: isShown && scenePhase == .active)) {
            await rise(isLive: isShown && scenePhase == .active)
        }
    }

    private func rise(isLive: Bool) async {
        guard isLive else {
            // Off screen mid-rise: finish at once. A rise never replays.
            if let target { rest(on: target) }
            return
        }
        let to = engagement.current
        guard to != target else { return rest(on: to) }
        let from = TodayEngagementPlan.start(onScreen: shown.count, target: target, engagement: engagement)
        target = to
        guard let plan = TodayEngagementPlan(from: from, to: to, max: engagement.max, reduceMotion: reduceMotion) else {
            return rest(on: to)
        }
        if let station {
            Task { await station.recordEngagementPresented(to) }
        }
        if display == nil || from < shown.count { rest(on: from) }
        display?.squashed = nil
        display?.lit = max(shown.lit, engagement.checkpointsLit(at: from))

        let clock = ContinuousClock()
        let began = clock.now
        for moment in plan.moments {
            do {
                try await clock.sleep(until: began.advanced(by: .seconds(moment.time)))
            } catch {
                return
            }
            play(moment.cue)
        }
    }

    private func play(_ cue: TodayEngagementPlan.Cue) {
        switch cue {
        case .leg(let leg):
            withAnimation(leg.curve.animation) { display?.value = Double(leg.to) }
        case .squash(let checkpoint):
            display?.squashed = checkpoint
        case .reach(let checkpoint):
            guard checkpoint > shown.lit else { return }
            display?.squashed = nil
            display?.lit = checkpoint
            reached[checkpoint - 1] += 1
        case .count(let count):
            display?.count = count
        case .finish:
            display?.isFull = true
            finishes += 1
        }
    }

    private func rest(on value: Int) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { display = TodayEngagementDisplay(rest: value, of: engagement) }
    }
}

/// Scratch over Video Store: done reads muted, anything still waiting reads white.
private struct TodayEngagementChores: View {
    let rows: [TodayEngagementChore]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(rows) { row in
                HStack(spacing: 6) {
                    TodayEngagementChoreGlyph(state: row.state)
                        .frame(width: 14, height: 14)
                    Text(row.name)
                        .fixedPublicFont(.text(13, .medium))
                        .foregroundStyle(row.state == .done ? PublicColor.muted : PublicColor.text)
                        .lineLimit(1)
                        .fixedSize()
                }
                .frame(height: 16)
                .offset(y: row.top)
            }
        }
        .frame(width: 68, height: TodayEngagementRow.height, alignment: .topLeading)
    }
}

private struct TodayEngagementChoreGlyph: View {
    let state: TodayBoard.Engagement.Chore

    var body: some View {
        let state = state
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            func circle(_ radius: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
            }
            switch state {
            case .todo:
                context.fill(circle(7), with: .color(PublicColor.recess))
                context.stroke(circle(6.25), with: .color(PublicColor.faint), lineWidth: 1.5)
            case .done:
                context.fill(circle(7), with: .linearGradient(
                    Gradient(colors: [PublicColor.liveGreen, PublicColor.lampGreen]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                var check = Path()
                check.addLines([CGPoint(x: 4.2, y: 7.2), CGPoint(x: 6.1, y: 9), CGPoint(x: 9.9, y: 5)])
                context.stroke(check, with: .color(PublicColor.checkInCheckInk),
                               style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            case .collect:
                context.fill(circle(7), with: .color(PublicColor.recess))
                context.stroke(circle(6.1), with: .color(PublicColor.liveGreen), lineWidth: 1.8)
                context.fill(circle(2.6), with: .color(PublicColor.liveGreen))
            }
        }
    }
}
