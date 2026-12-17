import StationCore
import SwiftUI
#if !os(watchOS)
import StationDesignKit

enum WatchColor {
    static let ground = PublicColor.black
    static let phosphor = PublicColor.lcdInk
    static let steel = PublicColor.aluminum
    static let detail = PublicColor.figureDim
    static let ice = PublicColor.gaugeIce
    static let orange = PublicColor.gaugeOrange
    static let text = PublicColor.text
    static let well = PublicColor.recess
    static let track = PublicColor.white.opacity(0.18)
}

enum WatchType {
    static let caption = SystemTypography().font(.text(12, .medium))
    static let value = SystemTypography().font(.text(14, .semibold))
    static let hero = SystemTypography().font(.text(30, .bold))
}

enum WatchRadius {
    static let well: CGFloat = 16
    static let bay: CGFloat = 2
}
#endif

extension WatchFinish {
    var tint: Color {
        switch self {
        case .anodized: WatchColor.steel
        case .smoked: WatchColor.ice
        case .chrono: WatchColor.orange
        case .stock, .crt: WatchColor.phosphor
        }
    }
}

struct WatchGauge: View {
    let glance: BatteryGlance
    let finish: WatchFinish

    private var chargeInk: Color {
        #if os(watchOS)
        glance.tone.color
        #else
        switch glance.level {
        case .charging: WatchColor.phosphor
        case .nearCap: PublicColor.amber
        case .full, .overflow: PublicColor.sidebarCobalt
        }
        #endif
    }

    private var eta: String { glance.fullTime ?? glance.status }

    var body: some View {
        Group {
            switch finish {
            case .stock:
                VStack(spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text("\(glance.value)").font(WatchType.hero)
                        Text("/\(glance.max)").foregroundStyle(WatchColor.detail)
                        Spacer(minLength: 2)
                        Text(eta).foregroundStyle(chargeInk)
                    }
                    BayBars(fractions: glance.fractions, tint: chargeInk, height: 6)
                }
                .padding(9).background(WatchColor.well, in: .rect(cornerRadius: WatchRadius.well))
            case .anodized, .chrono:
                HStack(spacing: 8) {
                    dial
                    if finish == .chrono {
                        VStack(spacing: 8) {
                            HStack(spacing: 2) {
                                ForEach(0..<8, id: \.self) { _ in Rectangle().frame(width: 3, height: 14) }
                            }
                            Image(systemName: "bolt.fill")
                            Text(glance.fraction.formatted(.percent.precision(.fractionLength(0))))
                        }.foregroundStyle(finish.tint)
                    }
                }
                .frame(maxWidth: .infinity)
                .background(finish == .chrono ? WatchColor.well : Color.clear, in: .rect(cornerRadius: WatchRadius.well))
            case .crt:
                VStack(spacing: 6) {
                    Text("\(glance.value)").font(WatchType.hero)
                    Text(eta).font(WatchType.value)
                    BayBars(fractions: glance.fractions, tint: finish.tint, height: 6)
                }
                .foregroundStyle(finish.tint)
                .padding(14)
                .background {
                    LinearGradient(colors: [finish.tint.opacity(0.32), WatchColor.ground], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Canvas { context, size in
                        var grid = Path()
                        for i in stride(from: CGFloat.zero, to: max(size.width, size.height), by: 19) {
                            grid.move(to: CGPoint(x: i, y: 0))
                            grid.addLine(to: CGPoint(x: i, y: size.height))
                            grid.move(to: CGPoint(x: 0, y: i))
                            grid.addLine(to: CGPoint(x: size.width, y: i))
                        }
                        context.stroke(grid, with: .color(finish.tint.opacity(0.18)), lineWidth: 0.6)
                    }
                }
                .clipShape(.rect(cornerRadius: WatchRadius.well))
            case .smoked:
                HStack(spacing: 5) {
                    VStack(alignment: .leading) {
                        Text("\(glance.value)").font(WatchType.hero)
                        Text(eta).foregroundStyle(finish.tint)
                            .minimumScaleFactor(0.64)
                    }
                    Spacer(minLength: 1)
                    Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                        ForEach(0..<3, id: \.self) { row in
                            GridRow {
                                ForEach(0..<4, id: \.self) { column in
                                    Capsule().fill(Double(4 * row + column) < 12 * glance.fraction ? finish.tint : WatchColor.track)
                                        .frame(width: 7, height: 21)
                                }
                            }
                        }
                    }
                }
                .padding(10)
                .background(LinearGradient(colors: [WatchColor.steel.opacity(0.65), finish.tint.opacity(0.18), WatchColor.well],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: WatchRadius.well))
            }
        }.font(WatchType.caption).lineLimit(1).minimumScaleFactor(0.6)
    }

    private var dial: some View {
        ZStack {
            Circle().fill(WatchColor.ground)
            if finish == .anodized {
                Circle().strokeBorder(LinearGradient(colors: [WatchColor.text, WatchColor.detail, WatchColor.text],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 5)
            }
            ForEach(0..<60, id: \.self) { tick in
                Rectangle().fill(Double(tick) / 60 < glance.fraction ? finish.tint : WatchColor.track)
                    .frame(width: 1.5, height: tick % 5 == 0 ? 8 : 4).offset(y: -45).rotationEffect(.degrees(Double(tick) * 6))
            }
            VStack(spacing: 1) {
                Text("\(glance.value)").font(WatchType.hero)
                Text(eta).font(WatchType.caption).foregroundStyle(finish.tint)
            }
        }.frame(width: 112, height: 112)
    }
}
