import SwiftUI

nonisolated public enum PublicKeyKind: Hashable, Sendable {
    case metal, lit
}

public struct PublicKeyStyle: ButtonStyle {
    private let kind: PublicKeyKind
    private let compact: Bool
    private let fillsWidth: Bool
    private let chromePress: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.stationSheetSurface) private var sheetSurface

    /// `chromePress` presses the key as raised chrome (08.16 M13): `PublicChromePressStyle` timing, no scale.
    public init(_ kind: PublicKeyKind = .metal, compact: Bool = false, fillsWidth: Bool = false, chromePress: Bool = false) {
        self.kind = kind
        self.compact = compact
        self.fillsWidth = fillsWidth
        self.chromePress = chromePress
    }

    private var haptic: SensoryFeedback { kind == .lit ? PublicHaptics.litKey : PublicHaptics.metalKey }

    @ViewBuilder
    public func makeBody(configuration: Configuration) -> some View {
        let face = configuration.label
            .publicText(PublicType.keyLabel, color: kind == .lit ? PublicColor.onLit : PublicColor.text)
            .lineLimit(1)
            .padding(.horizontal, compact ? 14 : 22)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .frame(height: compact ? PublicMetric.keyCompact : PublicMetric.key)
            .background {
                switch kind {
                case .metal: PublicSurface.metalKey().resolved(for: sheetSurface).equatable()
                case .lit: PublicSurface.litKey().equatable()
                }
            }
            .contentShape([.interaction, .accessibility], compact
                ? AnyShape(PublicHitArea(vertical: (PublicMetric.tap - PublicMetric.keyCompact) / 2))
                : AnyShape(Capsule()))
        if chromePress {
            PublicChromePressBody(label: face.publicChromeSink().opacity(isEnabled ? 1 : 0.5),
                                  isPressed: configuration.isPressed, haptic: haptic)
        } else {
            face
                .publicPressed(configuration.isPressed)
                .opacity(isEnabled ? 1 : 0.5)
                .sensoryFeedback(haptic, trigger: configuration.isPressed) { _, down in down }
        }
    }
}

/// A touch and VoiceOver area larger than what is drawn, so a small control keeps its look and still takes 44 pt.
nonisolated public struct PublicHitArea: Shape {
    let horizontal: CGFloat
    let vertical: CGFloat

    public init(horizontal: CGFloat = 0, vertical: CGFloat = 0) {
        self.horizontal = horizontal
        self.vertical = vertical
    }

    public func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: -horizontal, dy: -vertical))
    }
}

public extension View {
    func publicHitOutset(horizontal: CGFloat = 0, vertical: CGFloat = 0) -> some View {
        contentShape([.interaction, .accessibility], PublicHitArea(horizontal: horizontal, vertical: vertical))
    }
}

public extension ButtonStyle where Self == PublicKeyStyle {
    static func publicKey(_ kind: PublicKeyKind = .metal, compact: Bool = false, fillsWidth: Bool = false,
                          chromePress: Bool = false) -> PublicKeyStyle {
        PublicKeyStyle(kind, compact: compact, fillsWidth: fillsWidth, chromePress: chromePress)
    }
}

public struct MetalKey: View {
    private let title: String
    private let compact: Bool
    private let fillsWidth: Bool
    private let action: () -> Void

    public init(_ title: String, compact: Bool = false, fillsWidth: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.compact = compact
        self.fillsWidth = fillsWidth
        self.action = action
    }

    public var body: some View {
        Button(title, action: action).buttonStyle(.publicKey(.metal, compact: compact, fillsWidth: fillsWidth))
    }
}

public struct LitKey: View {
    private let title: String
    private let compact: Bool
    private let fillsWidth: Bool
    private let action: () -> Void

    public init(_ title: String, compact: Bool = false, fillsWidth: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.compact = compact
        self.fillsWidth = fillsWidth
        self.action = action
    }

    public var body: some View {
        Button(title, action: action).buttonStyle(.publicKey(.lit, compact: compact, fillsWidth: fillsWidth))
    }
}


nonisolated public enum PublicTickState: Hashable, Sendable {
    case open, pressed, claimed
}

public struct PublicTickFace: View {
    private let state: PublicTickState

    public init(_ state: PublicTickState) {
        self.state = state
    }

    public var body: some View {
        ZStack {
            switch state {
            case .open:
                Circle().strokeBorder(PublicColor.keyBezel, lineWidth: 1.5)
            case .pressed:
                Circle().fill(Color(rgba: 0xFFFFFF1A)).overlay { Circle().strokeBorder(PublicColor.muted, lineWidth: 1.5) }
            case .claimed:
                Circle().fill(PublicColor.up)
                PublicTickCheck().stroke(PublicColor.onLit, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .frame(width: 12, height: 10)
            }
        }
        .frame(width: 24, height: 24)
        .animation(PublicMotion.light, value: state)
    }
}

nonisolated private struct PublicTickCheck: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 1.5 / 12, y: rect.minY + rect.height * 5.2 / 10))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 4.5 / 12, y: rect.minY + rect.height * 8 / 10))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 10.5 / 12, y: rect.minY + rect.height * 1.8 / 10))
        return path
    }
}

public struct PublicTick: View {
    private let claimed: Bool
    private let label: String
    private let action: () -> Void
    @State private var claims = 0

    public init(claimed: Bool, label: String, action: @escaping () -> Void) {
        self.claimed = claimed
        self.label = label
        self.action = action
    }

    public var body: some View {
        Button {
            if !claimed { claims += 1 }
            action()
        } label: {
            EmptyView()
        }
        .buttonStyle(PublicTickStyle(claimed: claimed))
        .accessibilityLabel(label)
        .accessibilityValue(claimed ? "Claimed" : "Not claimed")
        .sensoryFeedback(PublicHaptics.success, trigger: claims)
    }
}

private struct PublicTickStyle: ButtonStyle {
    let claimed: Bool

    func makeBody(configuration: Configuration) -> some View {
        PublicTickFace(claimed ? .claimed : configuration.isPressed ? .pressed : .open)
            .frame(width: PublicMetric.tap, height: PublicMetric.tap)
            .contentShape(Rectangle())
            .publicPressed(configuration.isPressed)
    }
}
