import SwiftUI

public extension LipTone {
    var accessibilityLabel: String {
        switch self {
        case .green: "All clear"
        case .amber: "Needs attention soon"
        case .cobalt: "Battery full"
        case .crimson: "Needs attention now"
        case .unlit: "Idle"
        }
    }

    var lamp: PublicSurface {
        let bezel = PublicShadow.outer(0, 0, 0, 2, 0x0D0E10FF)
        func lit(_ edge: UInt32, _ core: UInt32) -> PublicSurface {
            PublicSurface(shape: .rounded(2), paints: [.horizontal([(edge << 8 | 0xFF, 0), (core << 8 | 0xFF, 0.5), (edge << 8 | 0xFF, 1)])],
                          shadows: [bezel, .outer(0, 0, 10, 0, core << 8 | 0x8C)])
        }
        switch self {
        case .green: return lit(0x26A641, 0x39D353)
        case .amber: return lit(0xC98A0C, 0xFFB400)
        case .cobalt: return lit(0x2A45D6, 0x5B82FF)
        case .crimson: return lit(0xC21A2E, 0xFF5466)
        case .unlit:
            return PublicSurface(shape: .rounded(2), paints: [.vertical([(0x26282CFF, 0), (0x3A3D42FF, 0.55), (0x4A4D53FF, 1)])],
                                 shadows: [.inset(0, 1, 1, 0, 0x000000B3), bezel, .outer(0, 1, 0, 0, 0xFFFFFF1A)])
        }
    }
}

public struct LipLamp: View {
    public static let slot = CGSize(width: 120, height: 20)
    public static let lamp = CGSize(width: 100, height: 4)

    private let tone: LipTone

    public init(tone: LipTone) {
        self.tone = tone
    }

    public var body: some View {
        tone.lamp.equatable()
            .frame(width: Self.lamp.width, height: Self.lamp.height)
            .id(tone)
            .transition(.opacity.animation(PublicMotion.light))
            .frame(width: Self.slot.width, height: Self.slot.height)
            .accessibilityElement()
            .accessibilityLabel(tone.accessibilityLabel)
    }
}

nonisolated public struct PublicBulb: Hashable, Sendable {
    public var name: String
    public var lit: Bool

    public init(_ name: String, lit: Bool) {
        self.name = name
        self.lit = lit
    }
}

public struct PublicBulbs: View {
    private let bulbs: [PublicBulb]

    public init(_ bulbs: [PublicBulb]) {
        self.bulbs = bulbs
    }

    public var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(bulbs.enumerated()), id: \.offset) { index, bulb in
                if index > 0 {
                    RoundedRectangle(cornerRadius: PublicRadius.tick)
                        .fill(bulbs[index - 1].lit && bulb.lit ? PublicColor.lampGreenDim : PublicColor.unlit)
                        .frame(height: 2)
                        .frame(minWidth: 4)
                }
                HStack(spacing: 5) {
                    PublicBulbLamp(lit: bulb.lit)
                    Text(bulb.name)
                        .publicText(PublicType.bulbName, color: bulb.lit ? PublicColor.detail : PublicColor.faint)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(bulbs.count { $0.lit }) of \(bulbs.count) dailies done")
        .accessibilityValue(bulbs.map { "\($0.name): \($0.lit ? "done" : "not done")" }.joined(separator: ", "))
    }
}

public struct PublicBulbLamp: View {
    private let lit: Bool

    public init(lit: Bool) {
        self.lit = lit
    }

    public var body: some View {
        Group {
            if lit {
                PublicSurface(shape: .capsule, paints: [.solid(PublicColor.lampGreen)],
                              shadows: [.inset(0, 1, 0, 0, 0xFFFFFF80), .outer(0, 0, 0, 2, 0x0B0C0EFF), .outer(0, 0, 8, 0, 0x39D3538C)])
            } else {
                PublicSurface(shape: .capsule, paints: [.solid(PublicColor.unlit)], shadows: [.outer(0, 0, 0, 2, 0x0B0C0EFF)])
            }
        }
        .frame(width: 10, height: 10)
        .animation(PublicMotion.light, value: lit)
    }
}

nonisolated public enum ActivityLampState: Hashable, Sendable {
    case done
    case coreDone
    case off
}

public struct ActivityLamp: View {
    private let state: ActivityLampState
    private let size: CGFloat

    public init(_ state: ActivityLampState, size: CGFloat = 16) {
        self.state = state
        self.size = size
    }

    public var body: some View {
        let color: Color = switch state {
        case .done: PublicColor.lampGreen
        case .coreDone: PublicColor.lampGreenDim
        case .off: PublicColor.lampOff
        }
        PublicSurface(shape: .rounded(min(6, size * 0.3)), paints: [.solid(color)],
                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF59), .inset(0, -7, 8, 0, 0x0000002E)])
            .equatable()
            .frame(width: size, height: size)
    }
}


nonisolated public struct PublicReadoutPips: Hashable, Sendable {
    public var dailies: [Bool]
    public var weeklies: [Bool]

    public init(dailies: [Bool], weeklies: [Bool]) {
        self.dailies = dailies
        self.weeklies = weeklies
    }

    var summary: String {
        "\(dailies.count { $0 }) of \(dailies.count) dailies, \(weeklies.count { $0 }) of \(weeklies.count) weeklies"
    }
}

struct PublicLCD: View {
    let text: String
    var pips: PublicReadoutPips?
    var batteryStatus: PublicHeadBatteryStatus?

    var body: some View {
        Group {
            if let batteryStatus {
                battery(batteryStatus)
            } else {
                HStack(spacing: 12) {
                    Text(text)
                        .fixedPublicFont(.lcd(12, .medium))
                        .tracking(1.2)
                        .foregroundStyle(PublicColor.lcdInk)
                        .publicGlow(PublicColor.lcdGlow, radius: 3)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.numericText())
                    if let pips {
                        PublicReadoutPipsCanvas(pips: pips).equatable()
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: PublicMetric.lcdHeight)
        .background {
            PublicSurface(shape: .rounded(PublicRadius.lcd), paints: [.solid(PublicColor.lcdGlass)],
                          shadows: [.inset(0, 2, 2, 0, 0x000000E6), .inset(0, 0, 0, 1, 0xFFFFFF0D), .outer(0, 1, 0, 0, 0xFFFFFF12)])
                .equatable()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(batteryStatus?.accessibilityValue ?? text.lowercased())
        .accessibilityValue(batteryStatus == nil ? pips?.summary ?? "" : "")
    }

    private func battery(_ status: PublicHeadBatteryStatus) -> some View {
        let ink = status.reading?.state.palette.ink ?? PublicColor.muted
        return HStack(spacing: 7) {
            BatteryChamberGlyph(status.reading?.state, size: 15)
            if let quantity = status.quantity {
                Text(quantity)
                    .fixedPublicFont(.lcd(13, .medium))
                    .contentTransition(.numericText())
                    .fixedSize()
            }
            BatteryChamberStrip(reading: status.reading, style: .lcd)
                .frame(minWidth: 34, idealWidth: 58, maxWidth: 58)
            Text(status.detail)
                .fixedPublicFont(.lcd(11, .medium))
                .publicGlow(ink.opacity(0.5), radius: 3)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
                .layoutPriority(1)
        }
        .foregroundStyle(ink)
    }
}

private struct PublicReadoutPipsCanvas: View, Equatable {
    let pips: PublicReadoutPips

    nonisolated private static let dot = CGSize(width: 5, height: 5)
    nonisolated private static let dash = CGSize(width: 9, height: 3)
    nonisolated private static let gap: CGFloat = 3
    nonisolated private static let groupGap: CGFloat = 8

    private static func width(_ count: Int, _ size: CGSize) -> CGFloat {
        count > 0 ? CGFloat(count) * size.width + CGFloat(count - 1) * gap : 0
    }

    var body: some View {
        let pips = pips
        let dots = Self.width(pips.dailies.count, Self.dot), dashes = Self.width(pips.weeklies.count, Self.dash)
        let between = dots > 0 && dashes > 0 ? Self.groupGap : 0
        Canvas { context, size in
            func draw(_ lit: [Bool], _ piece: CGSize, from x: CGFloat) {
                for (index, on) in lit.enumerated() {
                    let rect = CGRect(x: x + CGFloat(index) * (piece.width + Self.gap), y: (size.height - piece.height) / 2,
                                      width: piece.width, height: piece.height)
                    PublicDraw.surface(&context, in: rect, shape: .rounded(1),
                                       paints: [.solid(on ? PublicColor.lcdInk : PublicColor.lcdInk.opacity(0.12))],
                                       shadows: on ? [.outer(0, 0, 5, 0, 0x50FF7899)] : [])
                }
            }
            draw(pips.dailies, Self.dot, from: 0)
            draw(pips.weeklies, Self.dash, from: dots + between)
        }
        .frame(width: dots + between + dashes, height: Self.dot.height)
        .accessibilityHidden(true)
    }
}
