import StationCore
import SwiftUI
import WidgetKit

/// Shown instead of a reading until the iPhone has sent one; never a made-up zero.
nonisolated enum FaceGap {
    case unsynced
    case signedOut

    init?(_ snapshot: WatchStationSnapshot?) {
        guard let snapshot else { self = .unsynced; return }
        guard snapshot.battery == nil else { return nil }
        self = .signedOut
    }

    var title: String {
        switch self {
        case .unsynced: "Open iPhone"
        case .signedOut: "Sign in"
        }
    }

    var detail: String {
        switch self {
        case .unsynced: "Open Ridu Station on iPhone to sync"
        case .signedOut: "Sign in on iPhone to read Battery"
        }
    }
}

struct BatteryCircularFace: View {
    let snapshot: WatchStationSnapshot?
    let date: Date

    var body: some View {
        if let battery = snapshot?.battery {
            let glance = BatteryGlance(battery, at: date)
            ZStack {
                BayRing(fractions: glance.fractions, tint: glance.tone.color, lineWidth: 4)
                VStack(spacing: 0) {
                    Text("\(glance.value)")
                        .font(WatchType.faceLine)
                        .foregroundStyle(WatchColor.text)
                        .minimumScaleFactor(0.5)
                    Image(systemName: glance.isCharging ? "bolt.fill" : "exclamationmark")
                        .font(WatchType.kicker)
                        .foregroundStyle(glance.tone.color)
                        .widgetAccentable()
                }
                .lineLimit(1)
                .padding(8)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(glance.accessibilityLabel)
        } else {
            let gap = FaceGap(snapshot) ?? .unsynced
            ZStack {
                Circle().stroke(WatchColor.track, style: StrokeStyle(lineWidth: 4, dash: [3, 3]))
                    .padding(2)
                VStack(spacing: 1) {
                    Image(systemName: gap == .unsynced ? "iphone" : "person.crop.circle")
                        .font(WatchType.kicker)
                    Text(gap == .unsynced ? "SYNC" : "SIGN IN")
                        .font(WatchType.kicker)
                        .minimumScaleFactor(0.5)
                }
                .lineLimit(1)
                .padding(9)
                .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(gap.detail)
        }
    }
}

struct BatteryCornerFace: View {
    let snapshot: WatchStationSnapshot?
    let date: Date

    var body: some View {
        if let battery = snapshot?.battery {
            let glance = BatteryGlance(battery, at: date)
            Text("\(glance.value)")
                .font(WatchType.faceFigure)
                .foregroundStyle(WatchColor.text)
                .widgetCurvesContent()
                .widgetLabel {
                    Gauge(value: glance.fraction) {
                        Text("Battery")
                    } currentValueLabel: {
                        Text("\(glance.value)")
                    } minimumValueLabel: {
                        Text(Image(systemName: "bolt.fill"))
                    } maximumValueLabel: {
                        Text(glance.cornerLabel)
                    }
                    .tint(glance.tone.color)
                }
                .accessibilityLabel(glance.accessibilityLabel)
        } else {
            let gap = FaceGap(snapshot) ?? .unsynced
            Image(systemName: gap == .unsynced ? "iphone" : "person.crop.circle")
                .font(WatchType.faceFigure)
                .foregroundStyle(.secondary)
                .widgetLabel(gap.title)
                .accessibilityLabel(gap.detail)
        }
    }
}

struct BatteryRectangularFace: View {
    let snapshot: WatchStationSnapshot?
    let date: Date

    var body: some View {
        if let battery = snapshot?.battery {
            let glance = BatteryGlance(battery, at: date)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: "bolt.fill").foregroundStyle(glance.tone.color).widgetAccentable()
                    Text("BATTERY").foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Text(glance.status.uppercased()).foregroundStyle(glance.tone.color).widgetAccentable()
                }
                .font(WatchType.kicker)
                .lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Group {
                        Text("\(glance.value)").font(WatchType.faceFigure).foregroundStyle(WatchColor.text)
                        Text("/\(glance.max)").font(WatchType.caption).foregroundStyle(.secondary)
                    }
                    .fixedSize()
                    Spacer(minLength: 4)
                    if let fullAt = glance.fullTime {
                        ViewThatFits(in: .horizontal) {
                            Text("Full \(fullAt)")
                            Text(fullAt)
                            Color.clear.frame(width: 0, height: 0)
                        }
                        .font(WatchType.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                BayBars(fractions: glance.fractions, tint: glance.tone.color, height: 5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(glance.accessibilityLabel)
        } else {
            GapRectangle(gap: FaceGap(snapshot) ?? .unsynced)
        }
    }
}

struct BatteryInlineFace: View {
    let snapshot: WatchStationSnapshot?
    let date: Date

    var body: some View {
        if let battery = snapshot?.battery {
            let glance = BatteryGlance(battery, at: date)
            Label("\(glance.value)/\(glance.max) · \(glance.status)", systemImage: glance.symbol)
                .accessibilityLabel(glance.accessibilityLabel)
        } else {
            let gap = FaceGap(snapshot) ?? .unsynced
            Label("Ridu · \(gap.title)", systemImage: "iphone")
                .accessibilityLabel(gap.detail)
        }
    }
}

/// The Smart Stack card: Battery, today's four rituals and the deadline that matters most.
struct SmartStackFace: View {
    let snapshot: WatchStationSnapshot?
    let date: Date

    var body: some View {
        if let snapshot, let battery = snapshot.battery {
            let glance = BatteryGlance(battery, at: date)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text("\(glance.value)").font(WatchType.faceFigure).foregroundStyle(WatchColor.text)
                    Text("/\(glance.max)").font(WatchType.caption).foregroundStyle(WatchColor.muted)
                    Spacer(minLength: 4)
                    Text(glance.status).font(WatchType.caption).foregroundStyle(glance.tone.color)
                }
                .lineLimit(1)
                BayBars(fractions: glance.fractions, tint: glance.tone.color, height: 5)
                HStack(spacing: 6) {
                    RitualDots(dailies: snapshot.dailies.flatMap { $0.isCurrent(at: date) ? $0 : nil })
                    Spacer(minLength: 2)
                    LeadTimer(snapshot: snapshot, date: date)
                }
                .font(WatchType.caption)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        } else {
            GapRectangle(gap: FaceGap(snapshot) ?? .unsynced)
        }
    }
}

/// Engagement, Scratch Card, Video Store and Check-In, lit once done.
struct RitualDots: View {
    let dailies: WatchStationSnapshot.Dailies?

    var body: some View {
        HStack(spacing: 4) {
            ForEach(WatchStationSnapshot.Dailies.Ritual.allCases, id: \.self) { ritual in
                let state = dailies?.state(of: ritual) ?? .unknown
                Circle()
                    .fill(fill(state))
                    .overlay { Circle().strokeBorder(WatchColor.track, lineWidth: state == .open ? 1 : 0) }
                    .frame(width: 7, height: 7)
                    .widgetAccentable(state == .done)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private func fill(_ state: WatchStationSnapshot.Dailies.RitualState) -> Color {
        switch state {
        case .done: WatchColor.phosphor
        case .ready: WatchColor.amber
        case .open, .unknown: WatchColor.track
        }
    }

    private var label: String {
        guard let dailies else { return "Dailies not read today" }
        let left = WatchStationSnapshot.Dailies.Ritual.allCases.filter { dailies.state(of: $0) != .done }.count
        return left == 0 ? "Dailies done" : "\(left) dailies left"
    }
}

/// "Shiyu · 1d 4h", amber once Shiyu Defense is urgent.
struct LeadTimer: View {
    let snapshot: WatchStationSnapshot
    let date: Date

    var body: some View {
        if let lead = snapshot.leadTimer(at: date) {
            let urgency = lead.urgencyColor(at: date)
            Text("\(lead.shortTitle) · \(WatchCountdown.coarse(lead.closesAt.timeIntervalSince(date)))")
                .foregroundStyle(urgency ?? WatchColor.detail)
                .widgetAccentable(urgency != nil)
        }
    }
}

struct GapRectangle: View {
    let gap: FaceGap

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: gap == .unsynced ? "iphone" : "person.crop.circle")
                .font(WatchType.faceFigure)
                .foregroundStyle(WatchColor.phosphor)
                .widgetAccentable()
            VStack(alignment: .leading, spacing: 1) {
                Text("Ridu Station").font(WatchType.faceLine).foregroundStyle(WatchColor.text)
                Text(gap.detail).font(WatchType.caption).foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension WatchStationSnapshot.Deadline {
    /// Amber while an unfinished Shiyu Defense is urgent, red in its last day; nil otherwise.
    func urgencyColor(at date: Date) -> Color? {
        guard isUrgent(at: date) else { return nil }
        return closesAt.timeIntervalSince(date) < 86_400 ? WatchColor.red : WatchColor.amber
    }

    /// Fits a wrist row: "Shiyu", "Assault", or the event's own name.
    var shortTitle: String {
        switch kind {
        case .shiyuDefense: "Shiyu"
        case .deadlyAssault: "Assault"
        case .doubleDrop: "2× Drop"
        case .event: title
        }
    }
}
