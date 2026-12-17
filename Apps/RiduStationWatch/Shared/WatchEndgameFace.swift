import StationCore
import SwiftUI
import WidgetKit

extension WatchStationSnapshot {
    func bonus(at date: Date) -> Deadline? {
        openTimers(at: date).first { $0.kind == .doubleDrop }
    }
}

struct WatchEndgameFace: View {
    let snapshot: WatchStationSnapshot?
    let date: Date
    enum Layout { case page, stack, circle, rectangle }
    var layout = Layout.page
    var monochrome = false

    private var compact: Bool { layout != .page }
    private var mono: Bool { monochrome || snapshot?.isEstimate == true }
    private var stack: Bool { layout == .stack }
    private var circle: Bool { layout == .circle }

    var body: some View {
        if let snapshot, snapshot.uid != nil {
            let timers = snapshot.openTimers(at: date)
            VStack(spacing: 5) {
                if stack {
                    HStack {
                        AssaultMedallion(size: 14, monochrome: mono)
                        Text("Endgame")
                        Spacer()
                        if let read = snapshot.results?.assault, read.closes > date {
                            countdown(until: read.closes, in: snapshot)
                        }
                    }
                }
                ForEach([true, false], id: \.self) { assault in
                    let timer = timers.first {
                        switch $0.kind {
                        case .shiyuDefense: !assault
                        case .deadlyAssault: assault
                        default: false
                        }
                    }
                    if !circle || assault { line(snapshot, timer: timer, assault: assault) }
                }
                if !compact {
                    if snapshot.isEstimate == true { Text("Last sync · Offline") }
                    else if let read = snapshot.results?.shiyu, read.closes > date, let score = read.score {
                        Text("Critical Node · \(score.formatted())")
                    }
                }
            }
            .font(WatchType.caption).lineLimit(1).minimumScaleFactor(0.65)
        } else {
            Text("Open Ridu on iPhone").font(WatchType.caption)
        }
    }

    @ViewBuilder private func countdown(until deadline: Date, in snapshot: WatchStationSnapshot) -> some View {
        if snapshot.isEstimate == true {
            Text(snapshot.syncedAt.formatted(date: .omitted, time: .shortened)).font(WatchType.caption)
        } else {
            let left = deadline.timeIntervalSince(date)
            Text(WatchCountdown.precise(left)).font(WatchType.value)
                .foregroundStyle(mono ? WatchColor.text : left < 86400 ? WatchColor.amber : WatchColor.phosphor)
        }
    }

    private func line(_ snapshot: WatchStationSnapshot, timer: WatchStationSnapshot.Deadline?, assault: Bool) -> some View {
        let da = snapshot.results?.assault.flatMap { $0.closes == timer?.closesAt ? $0 : nil }
        let sd = snapshot.results?.shiyu.flatMap { $0.closes == timer?.closesAt ? $0 : nil }
        let stars: Int? = if case .deadlyAssault(let value, _) = timer?.kind { value } else { nil }
        let rating: String? = if case .shiyuDefense(.cleared(let grade, _, _)) = timer?.kind { grade.rawValue } else { nil }
        let progress: Int? = switch timer?.kind {
        case .shiyuDefense(.cleared(_, let count, _)), .shiyuDefense(.reached(let count)): count
        case .shiyuDefense(.notAttempted): 0
        default: nil
        }
        return VStack(alignment: circle ? .center : .leading, spacing: 4) {
            if !compact { Text(assault ? "Deadly Assault" : "Shiyu Defense").font(WatchType.value) }
            HStack(spacing: 4) {
                if assault {
                    AssaultMedallion(earned: (da?.stars ?? stars ?? 0) > 0, size: compact ? 15 : 19, monochrome: mono)
                    Text((da?.stars ?? stars).map { "\($0)/\(AssaultCycle.maxStars)" } ?? "—/9")
                } else {
                    if let rank = sd?.rating?.rawValue ?? rating { ShiyuMark(rank, size: compact ? 15 : 19, monochrome: mono) }
                    Text((sd?.frontier ?? progress).map { "\($0)/\(ShiyuCycle.frontierCount)" } ?? "—/7")
                }
                if !circle {
                    Spacer(minLength: 2)
                    if stack, assault, let da, da.score > 0 || da.runs?.isEmpty == false {
                        Text(da.score.formatted())
                    } else if let timer {
                        countdown(until: timer.closesAt, in: snapshot)
                    } else { Text("Tallying").font(WatchType.caption) }
                }
            }.font(compact ? WatchType.value : WatchType.faceFigure)
            if !compact, assault, let da, da.score > 0 || da.runs?.isEmpty == false {
                HStack(spacing: 4) {
                    ForEach(Array((da.runs ?? []).enumerated()), id: \.offset) { _, run in
                        if run.name == nil { Text("???") }
                        else {
                            HStack(spacing: 0) {
                                ForEach(0..<3, id: \.self) { AssaultMedallion(earned: $0 < run.stars, size: 11, monochrome: mono) }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    Text(da.score.formatted())
                }
            }
        }
        .padding(compact ? 0 : 9)
        .background(compact ? Color.clear : WatchColor.well, in: .rect(cornerRadius: WatchRadius.well))
    }
}
