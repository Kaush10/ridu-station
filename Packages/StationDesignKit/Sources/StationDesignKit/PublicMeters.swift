import SwiftUI

nonisolated public struct CellMeterReading: Hashable, Sendable {
    public static let cells = 16

    public let lit: Int
    public let capped: Bool

    /// `value` of `capacity` lights one cell per sixteenth, rounding down; at or over capacity every cell is red.
    public init(value: Int, capacity: Int) {
        capped = capacity > 0 && value >= capacity
        if capped {
            lit = Self.cells
        } else if capacity > 0, value > 0 {
            let product = UInt(value).multipliedFullWidth(by: UInt(Self.cells))
            let (quotient, _) = UInt(capacity).dividingFullWidth(product)
            lit = Int(min(UInt(Self.cells), quotient))
        } else {
            lit = 0
        }
    }
}


public struct CellMeter: View {
    private let reading: CellMeterReading

    public init(value: Int, capacity: Int) {
        reading = CellMeterReading(value: value, capacity: capacity)
    }

    public var body: some View {
        CellMeterCells(reading: reading)
            .equatable()
            .frame(height: 22)
            .padding(8)
            .publicSurface(.instrumentWell())
            .accessibilityElement()
            .accessibilityLabel(reading.capped ? "Battery full, every cell red" : "\(reading.lit) of \(CellMeterReading.cells) cells lit")
    }
    nonisolated static let cellGap: CGFloat = 4

    nonisolated static func cellWidth(for totalWidth: CGFloat) -> CGFloat? {
        guard totalWidth.isFinite else { return nil }
        let count = CellMeterReading.cells
        let width = (totalWidth - cellGap * CGFloat(count - 1)) / CGFloat(count)
        return width.isFinite && width > 0 ? width : nil
    }
}

private struct CellMeterCells: View, Equatable {
    let reading: CellMeterReading

    nonisolated static func == (a: CellMeterCells, b: CellMeterCells) -> Bool { a.reading == b.reading }

    var body: some View {
        let reading = reading
        Canvas { context, size in
            guard size.width.isFinite, size.height.isFinite, size.height > 0,
                  let width = CellMeter.cellWidth(for: size.width)
            else { return }
            let count = CellMeterReading.cells, gap = CellMeter.cellGap
            let lit: PublicPaint = reading.capped ? .vertical([(0xFF6B5EFF, 0), (0xE8322AFF, 1)]) : .vertical([(0x5CF27AFF, 0), (0x26A641FF, 1)])
            for index in 0..<count {
                let rect = CGRect(x: CGFloat(index) * (width + gap), y: 0, width: width, height: size.height)
                let on = index < reading.lit
                let first = index == 0 || (index == reading.lit && !on)
                let last = index == count - 1 || (index == reading.lit - 1 && on)
                let shape = PublicShape.corners(first ? 5 : 0, last ? 5 : 0, last ? 5 : 0, first ? 5 : 0)
                PublicDraw.fill(&context, shape.path(in: rect), in: CGRect(x: 0, y: 0, width: size.width, height: size.height),
                                with: on ? lit : .solid(PublicColor.lampOff))
            }
        }
    }
}

public struct PublicSegments: View {
    private let lit: Int
    private let total: Int

    public init(lit: Int, of total: Int) {
        self.total = max(1, total)
        self.lit = max(0, min(lit, self.total))
    }

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<total, id: \.self) { index in
                Group {
                    if index < lit {
                        PublicSurface(shape: .rounded(3), paints: [.vertical([(0x5CF27AFF, 0), (0x1FDC4AFF, 1)])],
                                      shadows: [.outer(0, 0, 6, 0, 0x39D35359)]).direct
                    } else {
                        PublicSurface(shape: .rounded(3), paints: [.solid(PublicColor.lampOff)]).direct
                    }
                }
                .frame(height: 5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(lit) of \(total)")
    }
}

public struct PublicBar: View {
    nonisolated public enum Tone: Hashable, Sendable {
        case silver, amber
    }

    private let fraction: Double
    private let tone: Tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ fraction: Double, tone: Tone = .silver) {
        self.fraction = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        self.tone = tone
    }

    public var body: some View {
        ZStack {
            PublicBarTrack()
            PublicBarFill(fraction: fraction, tone: tone)
                .animation(PublicMotion.unlessReduced(PublicMotion.fill, reduceMotion), value: fraction)
        }
        .padding(.vertical, -Self.glowRoom)
        .frame(height: 6)
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityValue(fraction.formatted(.percent.precision(.fractionLength(0))))
    }

    static let glowRoom: CGFloat = 4

    static func track(in size: CGSize) -> CGRect {
        let width = size.width.isFinite ? max(0, size.width) : 0
        let height = size.height.isFinite ? max(0, size.height - 2 * glowRoom) : 0
        return CGRect(x: 0, y: glowRoom, width: width, height: height)
    }
}

private struct PublicBarTrack: View {
    var body: some View {
        Canvas { context, size in
            PublicDraw.surface(&context, in: PublicBar.track(in: size), shape: .rounded(3),
                               paints: [.vertical([(0x121315FF, 0), (0x17181BFF, 1)])],
                               shadows: [.inset(0, 1, 2, 0, 0x000000BF), .outer(0, 1, 0, 0, 0xFFFFFF12)])
        }
    }
}

private struct PublicBarFill: View, Animatable {
    var fraction: Double
    let tone: PublicBar.Tone

    nonisolated var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    var body: some View {
        let fraction = fraction, tone = tone
        Canvas { context, size in
            let track = PublicBar.track(in: size)
            let clampedFraction = fraction.isFinite ? min(max(fraction, 0), 1) : 0
            let width = (track.width * clampedFraction).rounded()
            guard width.isFinite, width > 0, track.height > 0 else { return }
            context.clip(to: PublicShape.rounded(3).path(in: track))
            let fill = CGRect(x: track.minX, y: track.minY, width: width, height: track.height)
            switch tone {
            case .silver:
                PublicDraw.surface(&context, in: fill, shape: .rounded(3), paints: [.vertical([(0xF5F6F8FF, 0), (0xB9BDC4FF, 1)])])
            case .amber:
                PublicDraw.surface(&context, in: fill, shape: .rounded(3), paints: [.vertical([(0xFFCB4DFF, 0), (0xFFB400FF, 1)])],
                                   shadows: [.outer(0, 0, 6, 0, 0xFFB40059)])
            }
        }
    }
}

public struct PublicDelta: View {
    nonisolated public enum Direction: Hashable, Sendable {
        case up, down
    }

    private let text: String
    private let direction: Direction

    public init(_ text: String, _ direction: Direction) {
        self.text = text
        self.direction = direction
    }

    public var body: some View {
        Text(text)
            .publicText(direction == .up ? PublicType.deltaUp : PublicType.deltaDown)
            .lineLimit(1)
            .contentTransition(.numericText())
    }
}

public struct PublicGrade: View {
    private let grade: String
    private let whisper: Bool

    public init(_ grade: String, whisper: Bool = false) {
        self.grade = grade
        self.whisper = whisper
    }

    public var body: some View {
        Text(grade).publicText(whisper ? PublicType.gradeWhisper : PublicType.grade).lineLimit(1)
    }
}

nonisolated public enum PublicRarity: Hashable, Sendable {
    case s, a

    public var color: Color {
        switch self {
        case .s: PublicColor.rankS
        case .a: PublicColor.rankA
        }
    }
}

public struct RarityLine: View {
    private let rarity: PublicRarity
    private let height: CGFloat

    public init(_ rarity: PublicRarity, height: CGFloat = PublicMetric.rarityLine) {
        self.rarity = rarity
        self.height = height
    }

    public var body: some View {
        let safeHeight = height.isFinite ? max(0, height) : 0
        Rectangle().fill(rarity.color).frame(height: safeHeight).accessibilityHidden(true)
    }
}
