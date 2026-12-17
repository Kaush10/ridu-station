import StationCore
import StationDesignKit
import SwiftUI

extension PublicWidgetFaceView {
    var assault: PublicWidgetSnapshot.Assault? {
        guard let read = face.results?.assault,
              face.endgame.assault == nil || read.closes == face.endgame.assault?.closes else { return nil }
        return read
    }

    var shiyu: PublicWidgetSnapshot.Shiyu? {
        guard let read = face.results?.shiyu,
              face.endgame.shiyu == nil || read.closes == face.endgame.shiyu?.closes else { return nil }
        return read
    }

    private var da: String { assault.map { "\($0.stars)/\($0.maxStars)" } ?? "—/9" }
    private var sd: String { (shiyu.map { String($0.frontier) } ?? "—") + "/\(ShiyuCycle.frontierCount)" }
    private var showScores: Bool { preset?.scores != false }
    private var runs: [PublicWidgetSnapshot.Trial] { assault?.runs ?? [] }
    private var compact: Bool { small || size == .rectangular || size == .circular }
    private var mono: Bool { monochrome || [.rectangular, .inline, .circular].contains(size) }

    private func countdown(_ deadline: Date) -> Text {
        if face.battery.isEstimate { return Text(face.readAt.map(time) ?? "Offline") }
        if liveClock && deadline.timeIntervalSince(face.date) < 86400 {
            return Text(.currentDate, format: .offset(to: deadline, allowedFields: [.hour, .minute], sign: .never))
        }
        return Text(left(deadline))
    }

    func clock(_ clock: PublicWidgetFace.EndgameClock?) -> some View {
        let saved = face.battery.isEstimate
        let label = saved ? Text(face.readAt.map { "Saved " + time($0) } ?? "Offline") :
            clock.map { countdown($0.closes) } ?? Text("Tallying")
        return label.dial(compact ? 13 : 16, .semibold,
            saved || mono ? PublicColor.figureDim : clock?.isClosingSoon(at: face.date) == true ? PublicColor.amber : PublicColor.lcdInk)
    }

    private func mark(assault: Bool, size: CGFloat) -> some View {
        Group {
            if assault {
                AssaultMedallion(earned: (self.assault?.stars ?? 0) > 0, size: size, monochrome: mono)
            } else if let rank = shiyu?.rating {
                ShiyuMark(rank.rawValue, size: size, monochrome: mono)
            }
        }
    }

    private func result(_ assault: Bool, size: CGFloat) -> some View {
        HStack(spacing: 6) {
            if !assault || compact { mark(assault: assault, size: min(34, size * 0.9)) }
            Text(!assault && large ? "Frontier " + sd : assault ? da : sd).dial(size, .bold).tracking(-0.6)
            if assault && !compact { mark(assault: true, size: size * 0.64) }
        }
    }

    private func row(_ assault: Bool) -> some View {
        HStack(spacing: 3) {
            result(assault, size: small ? 22 : 16)
            Spacer(minLength: 1)
            clock(assault ? face.endgame.assault : face.endgame.shiyu)
        }
    }

    private func caption(_ title: String) -> some View {
        Text(title).dial(11, .bold, PublicColor.figureDim).tracking(1.5)
    }

    private func stars(_ trial: PublicWidgetSnapshot.Trial, size: CGFloat) -> some View {
        HStack(spacing: size > 12 ? 3 : 1) {
            ForEach(0..<3, id: \.self) { AssaultMedallion(earned: $0 < trial.stars, size: size, monochrome: mono) }
        }.accessibilityElement(children: .ignore).accessibilityLabel("\(trial.stars) of 3 stars")
    }

    @ViewBuilder private var summary: some View {
        HStack(spacing: 6) {
            ForEach(Array(runs.enumerated()), id: \.offset) { _, run in
                if run.name == nil || preset?.maskAll == true { Text("???").dial(12) }
                else { stars(run, size: 11) }
            }
        }
    }

    private func percent(_ value: Double) -> String {
        "Top " + value.formatted(.number.precision(.fractionLength(0...2))) + "%"
    }

    private var cycleState: String? {
        if face.battery.isEstimate { return "OFFLINE" }
        if face.endgame.assault == nil || face.endgame.shiyu == nil { return "RESET WINDOW" }
        if face.endgame.assault?.isComplete == true && (shiyu?.frontier ?? 0) == ShiyuCycle.frontierCount { return "ALL CLEAR" }
        if assault?.stars == 0 && runs.isEmpty && shiyu?.outcome == .notAttempted { return "NEW CYCLE" }
        return nil
    }

    private func cycleProgress(_ isAssault: Bool) -> some View {
        let timer = isAssault ? face.endgame.assault : face.endgame.shiyu
        return VStack(alignment: .leading, spacing: 8) {
            Text(isAssault ? "Deadly Assault" : "Shiyu Defense").dial(14)
            if timer == nil && !face.battery.isEstimate {
                Text(isAssault ? "Tallying" : "Resets").dial(20, .semibold)
                if (isAssault && assault != nil) || (!isAssault && shiyu != nil) {
                    Text("Final " + (isAssault ? da : sd)).dial(15, .medium, PublicColor.amber)
                }
            } else {
                result(isAssault, size: 23)
                clock(timer)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder var endgame: some View {
        if size == .medium, let state = cycleState, preset?.focus ?? .dual == .dual {
            VStack(alignment: .leading, spacing: 10) {
                caption(state)
                Divider()
                HStack(spacing: 16) {
                    cycleProgress(true)
                    Divider()
                    cycleProgress(false)
                }.frame(height: 88)
            }.padding(.horizontal, 22)
        } else if small {
            VStack(alignment: .leading, spacing: 7) {
                if preset?.focus != .shiyu {
                    caption("ASSAULT")
                    row(true)
                    if preset?.focus == .assault { summary }
                }
                if preset?.focus == nil || preset?.focus == .dual { Divider().padding(.vertical, 6) }
                if preset?.focus != .assault {
                    caption("SHIYU")
                    row(false)
                    if preset?.focus == .shiyu, showScores, let score = shiyu?.score { Text(score.formatted()).dial(16) }
                }
            }.padding(.horizontal, 20)
        } else if large {
            VStack(alignment: .leading, spacing: 10) {
                if preset?.focus != .shiyu {
                    caption("DEADLY ASSAULT")
                    result(true, size: 40)
                    if showScores, let assault, !runs.isEmpty || assault.score > 0 {
                        Text(assault.score.formatted() + (assault.percent.map { " · " + percent($0) } ?? "")).dial(16)
                    }
                    clock(face.endgame.assault)
                    ForEach(Array(runs.enumerated()), id: \.offset) { _, run in
                        HStack {
                            Text(preset?.maskAll == true ? "???" : run.name ?? "???").dial(15)
                            Spacer()
                            stars(run, size: 16)
                            if showScores { Text(run.score.formatted()).dial(15, .semibold).frame(width: 92, alignment: .trailing) }
                        }.frame(height: 22)
                    }
                }
                if preset?.focus != .assault {
                    Divider()
                    HStack { caption("SHIYU DEFENSE"); Spacer(); clock(face.endgame.shiyu) }
                    HStack {
                        result(false, size: 25)
                        Spacer()
                        if showScores, let score = shiyu?.score { Text(score.formatted()).dial(20, .bold) }
                    }
                    if let shiyu, shiyu.rating != nil, showScores {
                        HStack {
                            Text("Critical Node" + (shiyu.seconds.map { String(format: " · %d:%02d", $0 / 60, $0 % 60) } ?? ""))
                            Spacer()
                            if let rank = shiyu.rank { Text(percent(Double(rank) / 100)) }
                        }.dial(14, .medium, PublicColor.figureDim)
                    }
                }
            }.padding(20)
        } else {
            HStack {
                if preset?.focus != .shiyu {
                    VStack(alignment: .leading, spacing: 5) {
                        caption("DEADLY ASSAULT")
                        result(true, size: 35)
                        if showScores, let assault, !runs.isEmpty || assault.score > 0 { Text(assault.score.formatted()).dial(16) }
                        summary
                        clock(face.endgame.assault)
                    }
                }
                Spacer(minLength: 0)
                if preset?.focus != .assault {
                    VStack(alignment: .leading, spacing: 6) {
                        caption(hasArt ? "SHIYU" : "SHIYU DEFENSE")
                        result(false, size: 24)
                        if shiyu?.rating != nil { Text("Critical Node").dial(14) }
                        if showScores, let score = shiyu?.score { Text(score.formatted()).dial(15) }
                        clock(face.endgame.shiyu)
                    }.frame(width: hasArt ? 100 : 145, alignment: .leading)
                }
            }.padding(.horizontal, 22)
        }
    }

    @ViewBuilder var accessory: some View {
        if face.proxy == nil || (kind == .station && face.battery.current == nil) {
            Text("Sign in").dial(14)
        } else if kind == .endgame {
            switch size {
            case .inline:
                HStack(spacing: 4) {
                    mark(assault: true, size: 14)
                    Text(da)
                    if let timer = face.endgame.assault { countdown(timer.closes) }
                    Text("·")
                    mark(assault: false, size: 14)
                    Text(sd)
                    if let timer = face.endgame.shiyu { countdown(timer.closes) }
                }.dial(14)
            case .circular:
                VStack(spacing: 0) {
                    result(true, size: 11)
                    if let timer = face.endgame.assault { countdown(timer.closes).dial(9) }
                    Divider().frame(width: 38)
                    result(false, size: 11)
                    if let timer = face.endgame.shiyu { countdown(timer.closes).dial(9) }
                }
            default:
                VStack(spacing: 7) { row(true); row(false) }
            }
        } else if size == .circular {
            ZStack {
                Circle().stroke(PublicColor.white.opacity(0.28), lineWidth: 4)
                Circle().trim(from: 0, to: CGFloat(face.battery.current ?? 0) / CGFloat(max(1, face.battery.max)))
                    .stroke(lineWidth: 4).rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("\(face.battery.current ?? 0)").dial(21, .bold)
                    Text(bonus != nil ? "2×" : "ϟ").dial(11, .bold)
                }
            }.padding(4).accessibilityElement(children: .ignore).accessibilityLabel("Battery \(units), \(eta)")
        } else if size == .inline {
            Text("ϟ \(units) · \(eta)" + (bonus.map { " · 2× " + left($0.ends) } ?? "")).dial(14)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                Label(units, systemImage: "bolt.fill").dial(17, .bold)
                Text(eta).dial(14)
                if let bonus { Text("2× \(bonus.name) · \(left(bonus.ends))").dial(13) }
                else { ChargeRail(face.battery.current ?? 0, max: face.battery.max, tint: PublicColor.white).frame(height: 5) }
            }
        }
    }
}
