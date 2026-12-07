import StationCore
import SwiftUI

struct TodayPage: View {
    let station: WatchStation
    let snapshot: WatchStationSnapshot

    var body: some View {
        TimelineView(.everyMinute) { context in
            ScrollView {
                TodayContent(station: station, snapshot: snapshot, date: context.date)
            }
            .scrollIndicators(.hidden)
            .containerBackground(glow(at: context.date), for: .tabView)
        }
        .navigationTitle("Today")
    }

    private func glow(at date: Date) -> LinearGradient {
        let tone = snapshot.battery.map { WatchTone($0.level(at: date)) } ?? .accent
        return LinearGradient(colors: [tone.color.opacity(0.22), WatchColor.ground], startPoint: .top, endPoint: .center)
    }
}

struct TodayContent: View {
    let station: WatchStation
    let snapshot: WatchStationSnapshot
    let date: Date

    var body: some View {
        VStack(spacing: 6) {
            BatteryHero(battery: snapshot.battery, date: date)
            if let dailies = snapshot.dailies, dailies.isCurrent(at: date) {
                RitualsWell(dailies: dailies)
                CheckInControl(station: station, uid: snapshot.uid, offered: station.state.offersClaim(at: date))
                PassPill(dailies: dailies)
            }
        }
    }
}

/// The live Battery: readout, the four bays, and when it caps, or a warning once it has.
struct BatteryHero: View {
    let battery: WatchStationSnapshot.Battery?
    let date: Date

    var body: some View {
        Well {
            if let battery {
                let glance = BatteryGlance(battery, at: date)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Kicker("Battery")
                        Spacer(minLength: 4)
                        Text(glance.status)
                            .font(WatchType.caption)
                            .foregroundStyle(glance.tone.color)
                            .lineLimit(1)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Group {
                            Text("\(glance.value)").font(WatchType.hero).foregroundStyle(WatchColor.text)
                            Text("/\(glance.max)").font(WatchType.heroUnit).foregroundStyle(WatchColor.muted)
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
                            .foregroundStyle(WatchColor.detail)
                        }
                    }
                    .lineLimit(1)
                    BayBars(fractions: glance.fractions, tint: glance.tone.color, height: 7, spacing: 3)
                    if !glance.isCharging {
                        Label(glance.level == .full ? "Capped · not charging" : "Over cap · not charging",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(WatchType.caption)
                            .foregroundStyle(WatchColor.red)
                            .lineLimit(2)
                            .padding(.top, 2)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(glance.accessibilityLabel)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Kicker("Battery")
                    Text("Sign in on iPhone to read Battery")
                        .font(WatchType.row)
                        .foregroundStyle(WatchColor.detail)
                }
            }
        }
    }
}

/// Engagement, Scratch Card, Video Store and Check-In as four lamps.
struct RitualsWell: View {
    let dailies: WatchStationSnapshot.Dailies

    var body: some View {
        Well(padding: 8) {
            HStack(spacing: 0) {
                ForEach(WatchStationSnapshot.Dailies.Ritual.allCases, id: \.self) { ritual in
                    RitualLamp(ritual: ritual, dailies: dailies)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

struct RitualLamp: View {
    let ritual: WatchStationSnapshot.Dailies.Ritual
    let dailies: WatchStationSnapshot.Dailies

    private var state: WatchStationSnapshot.Dailies.RitualState { dailies.state(of: ritual) }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().fill(state == .done ? WatchColor.phosphor : state == .ready ? WatchColor.amber : WatchColor.track)
                if ritual == .engagement, state != .done {
                    Circle().trim(from: 0, to: Double(dailies.engagementCurrent) / Double(max(1, dailies.engagementMax)))
                        .stroke(WatchColor.phosphor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(1.25)
                }
                Image(systemName: symbol)
                    .font(WatchType.kicker)
                    .foregroundStyle(state == .done || state == .ready ? WatchColor.onPhosphor : WatchColor.detail)
            }
            .frame(width: 26, height: 26)
            Text(caption)
                .font(WatchType.caption)
                .foregroundStyle(state == .ready ? WatchColor.amber : WatchColor.detail)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(spoken)")
    }

    private var symbol: String {
        switch ritual {
        case .engagement: "bolt.fill"
        case .scratchCard: "ticket.fill"
        case .videoStore: "film.fill"
        case .checkIn: "checkmark.seal.fill"
        }
    }

    private var caption: String {
        switch ritual {
        case .engagement: "\(dailies.engagementCurrent)"
        case .scratchCard: "Card"
        case .videoStore: state == .ready ? "Collect" : "Store"
        case .checkIn: "Sign"
        }
    }

    private var name: String {
        switch ritual {
        case .engagement: "Engagement \(dailies.engagementCurrent) of \(dailies.engagementMax)"
        case .scratchCard: "Scratch Card"
        case .videoStore: "Video Store"
        case .checkIn: "Check-In"
        }
    }

    private var spoken: String {
        switch state {
        case .done: "done"
        case .open: "not done"
        case .ready: "ready to collect"
        case .unknown: "not read"
        }
    }
}

/// The Watch's one action. Shown only while today is unsigned; answers in place.
struct CheckInControl: View {
    let station: WatchStation
    let uid: GameUID?
    let offered: Bool

    var body: some View {
        VStack(spacing: 4) {
            switch station.state.claim {
            case .claimed:
                Label("Checked in", systemImage: "checkmark.circle.fill")
                    .font(WatchType.action)
                    .foregroundStyle(WatchColor.phosphor)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .transition(.scale.combined(with: .opacity))
            case .ready, .sending, .failed:
                if offered { claimButton }
            }
            if case .failed(let reason) = station.state.claim {
                Label(reason, systemImage: "iphone")
                    .font(WatchType.caption)
                    .foregroundStyle(WatchColor.amber)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity)
            }
        }
        .animation(WatchMotion.settle, value: station.state.claim)
    }

    private var claimButton: some View {
        let sending = station.state.claim == .sending
        return Button {
            guard let uid else { return }
            Task { await station.claimDailyCheckIn(uid: uid) }
        } label: {
            HStack(spacing: 6) {
                if sending {
                    ProgressView().tint(WatchColor.onPhosphor).frame(width: 18, height: 18)
                } else {
                    Image(systemName: "checkmark.seal.fill")
                }
                Text(sending ? "Claiming…" : "Claim Check-In")
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .font(WatchType.action)
            .foregroundStyle(WatchColor.onPhosphor)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(WatchColor.phosphor)
        .allowsHitTesting(!sending)
    }
}

/// Inter-Knot Pass days left, and whether today's reward is still waiting.
struct PassPill: View {
    let dailies: WatchStationSnapshot.Dailies

    var body: some View {
        if let days = dailies.interKnotDaysLeft {
            let left = days == 0 ? "Last day" : "\(days)d left"
            HStack(spacing: 6) {
                Image(systemName: "creditcard.fill").foregroundStyle(WatchColor.muted)
                ViewThatFits(in: .horizontal) {
                    Text("Pass · \(left)")
                    Text(left)
                    Text(days == 0 ? "Last" : "\(days)d")
                }
                .foregroundStyle(days == 0 ? WatchColor.amber : WatchColor.detail)
                Spacer(minLength: 4)
                if dailies.interKnotClaimedToday == false {
                    Text("Unclaimed").foregroundStyle(WatchColor.amber).layoutPriority(1)
                }
            }
            .font(WatchType.caption)
            .lineLimit(1)
            .accessibilityLabel("Inter-Knot Pass, \(left)" + (dailies.interKnotClaimedToday == false ? ", unclaimed today" : ""))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(WatchColor.well, in: Capsule())
            .accessibilityElement(children: .ignore)
        }
    }
}
