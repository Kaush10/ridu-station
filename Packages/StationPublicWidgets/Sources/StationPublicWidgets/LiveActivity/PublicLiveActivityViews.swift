import StationCore
import StationDesignKit
import StationPublicUI
import SwiftUI

struct PublicLiveActivityParts: Sendable {
    let state: PublicLiveActivity.ContentState
    let isStale: Bool
    var date: Date?
    var library = WidgetLibrary()

    var batteryValue: Int? {
        guard case .battery(let battery) = state.content else { return nil }
        let boundary = isStale ? state.content.staleDate : nil
        return battery.projected(at: max(date ?? battery.valueAt, boundary ?? battery.valueAt))
    }
    var portrait: CGImage? {
        guard case .endgame(let game) = state.content, game.mode == .deadlyAssault, !isStale else { return nil }
        return library.livePortrait(for: game.trials?.first)
    }

    var isCapped: Bool {
        guard case .battery(let battery) = state.content else { return false }
        return (batteryValue ?? battery.value) >= battery.max
    }

    var tone: Color {
        if isCapped { return PublicColor.sidebarCobalt }
        if case .endgame(let game) = state.content, game.mode == .shiyuDefense { return PublicColor.lcdInk }
        return PublicColor.amber
    }

    var name: String {
        switch state.content {
        case .battery: "Battery"
        case .endgame(let game): game.mode == .deadlyAssault ? "Deadly Assault" : "Shiyu Defense"
        }
    }

    var value: String {
        switch state.content {
        case .battery(let battery): "\(batteryValue ?? battery.value)"
        case .endgame(let game):
            if game.mode == .deadlyAssault { (game.stars.map(String.init) ?? "—") + "/\(game.maxStars)" }
            else { (game.frontier.map(String.init) ?? "—") + "/\(ShiyuCycle.frontierCount)" }
        }
    }

    @ViewBuilder var mark: some View {
        switch state.content {
        case .battery: Image(systemName: "bolt.fill").foregroundStyle(tone)
        case .endgame(let game):
            if game.mode == .deadlyAssault { AssaultMedallion(earned: (game.stars ?? 0) > 0, size: 20) }
            else if let rating = game.rating { ShiyuMark(rating, size: 20) }
            else { Image(systemName: "shield") }
        }
    }
}

extension EnvironmentValues {
    @Entry var publicFrozenClock: Date?
}

private struct LiveTime: View {
    let parts: PublicLiveActivityParts
    @Environment(\.publicFrozenClock) private var frozen

    var body: some View {
        Group {
            if parts.isCapped { Text("Capped") }
            else if parts.isStale, case .endgame = parts.state.content { Text("Ended") }
            else {
                let date = parts.state.episode.anchor
                if let frozen { Text(PublicWidgetFaceView.remaining(date, at: frozen)) }
                else { Text(.currentDate, format: .offset(to: date, allowedFields: [.hour, .minute], sign: .never)).monospacedDigit() }
            }
        }.foregroundStyle(parts.tone).multilineTextAlignment(.trailing).lineLimit(1)
    }
}

struct PublicLiveActivityCard: View {
    let parts: PublicLiveActivityParts
    var expanded = false
    var small = false
    @Environment(\.isLuminanceReduced) private var reduced
    @Environment(\.publicFrozenClock) private var frozen

    var standby = false
    private var showArt: Bool { !small && !expanded && !reduced && !standby }

    var body: some View {
        let portrait = showArt ? parts.portrait : nil
        VStack(alignment: .leading, spacing: small ? 3 : expanded ? 5 : 7) {
            HStack(spacing: 6) {
                if !expanded { parts.mark.accessibilityHidden(true) }
                Text(parts.name)
                Spacer(minLength: 0)
                if small { LiveTime(parts: parts) }
            }.font(SystemTypography().font(.text(small ? 12 : standby ? 21 : 17, .semibold)))
            switch parts.state.content {
            case .battery(let reading): battery(reading)
            case .endgame(let game): endgame(game, artwork: portrait != nil)
            }
        }
        .font(SystemTypography().font(.text(small ? 12 : 15)))
        .lineLimit(1).minimumScaleFactor(0.68).foregroundStyle(PublicColor.text)
        .padding(expanded ? 1 : small ? 7 : standby ? 28 : 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if let portrait {
                GeometryReader { proxy in
                    Image(decorative: portrait, scale: 1).resizable().scaledToFill()
                        .frame(width: proxy.size.width * 0.62, height: proxy.size.height, alignment: .top)
                        .clipped()
                        .overlay { LinearGradient(colors: [PublicColor.recess, .clear], startPoint: .leading, endPoint: .trailing) }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .opacity(reduced ? 0.64 : 1)
        .privacySensitive()
    }

    private var count: some View {
        Text(parts.value).font(SystemTypography().font(.text(small ? 24 : standby ? 58 : reduced ? 29 : 42, .bold)))
    }

    private var timer: some View {
        LiveTime(parts: parts).font(SystemTypography().font(.text(standby ? 28 : 20, .bold)))
    }

    @ViewBuilder private func battery(_ reading: PublicLiveActivity.Battery) -> some View {
        HStack(spacing: 6) {
            if !expanded {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    count
                    Text("/\(reading.max)").foregroundStyle(PublicColor.figureDim)
                }
                Spacer(minLength: 0)
            }
            VStack(alignment: expanded ? .leading : .trailing, spacing: 2) {
                if !expanded && !small && !reduced {
                    HStack(spacing: 4) {
                        timer
                        if !standby && !parts.isCapped { Text("to cap").foregroundStyle(parts.tone) }
                    }
                }
                if parts.isCapped {
                    if let reserve = reading.reserve { Text("Reserve +\(reserve) est.") }
                    else if expanded { Text("Capped") }
                } else if standby { Text("Until full") }
                else if !small { Text("Full at " + reading.fullAt.formatted(date: .omitted, time: .shortened)) }
            }
        }
        ChargeRail(parts.batteryValue ?? reading.value, max: reading.max, tint: parts.tone)
            .frame(height: small || expanded || reading.bonus != nil ? 6 : 11)
        if !reduced, !parts.isStale, let bonus = reading.bonus, bonus.ends > (frozen ?? Date()), !parts.isCapped {
            HStack {
                Label("2× " + bonus.name, systemImage: "cup.and.saucer")
                Spacer(minLength: 2)
                if let frozen { Text(PublicWidgetFaceView.remaining(bonus.ends, at: frozen) + " left") }
                else { Text(.currentDate, format: .offset(to: bonus.ends, allowedFields: [.day, .hour, .minute], sign: .never)) }
            }.foregroundStyle(PublicColor.bonus)
        }
    }

    @ViewBuilder private func endgame(_ game: PublicLiveActivity.Endgame, artwork: Bool) -> some View {
        let assault = game.mode == .deadlyAssault
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if !expanded {
                count
                if !assault && !small { Text("Frontiers") }
            }
            if !artwork && !expanded { Spacer(minLength: 0) }
            if assault && (artwork || expanded || small), let score = game.score {
                Text(score.formatted() + (expanded ? " points" : ""))
            } else if !expanded && !small && !reduced {
                VStack(alignment: .trailing) {
                    timer
                    if assault, let score = game.score { Text(score.formatted() + " points") }
                }
            }
        }
        if !assault {
            if let score = game.score { Text("Critical Node · " + score.formatted()) }
            if let frontier = game.frontier { ChargeRail(frontier, max: ShiyuCycle.frontierCount, tint: parts.tone, count: 7).frame(height: 7) }
        } else if let runs = game.trials {
            HStack(spacing: 12) {
                ForEach(Array(runs.enumerated()), id: \.offset) { _, run in
                    if run.name == nil { Text("???") }
                    else {
                        HStack(spacing: 2) {
                            ForEach(0..<3, id: \.self) { AssaultMedallion(earned: $0 < run.stars, size: small ? 10 : 14) }
                        }
                    }
                }
            }
        }
        if artwork { LiveTime(parts: parts).font(SystemTypography().font(.text(17, .bold))) }
    }
}

struct PublicLiveActivityCompact: View {
    enum Side { case leading, trailing, minimal }
    let parts: PublicLiveActivityParts
    let side: Side

    var body: some View {
        Group {
            switch side {
            case .leading:
                HStack(spacing: 4) { parts.mark; Text(parts.value) }
                    .accessibilityElement(children: .ignore).accessibilityLabel("\(parts.name) \(parts.value)")
            case .minimal:
                if case .battery = parts.state.content {
                    Text(parts.value).font(SystemTypography().font(.text(10, .bold)))
                        .frame(width: 30, height: 30).overlay { Circle().stroke(parts.tone, lineWidth: 2) }
                } else { parts.mark }
            case .trailing:
                if parts.isCapped { Text("Full") }
                else { LiveTime(parts: parts).frame(maxWidth: 74) }
            }
        }
        .font(SystemTypography().font(.text(15, .bold))).foregroundStyle(parts.tone)
    }
}
