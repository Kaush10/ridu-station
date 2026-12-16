import SwiftUI

nonisolated public enum PublicKeyKind: Hashable, Sendable {
    case metal, lit

    var ink: Color { self == .lit ? PublicColor.onLit : PublicColor.text }
}

public struct PublicKeyStyle: ButtonStyle {
    private let kind: PublicKeyKind
    private let height: CGFloat
    private let fillsWidth: Bool
    private let label: PublicTextStyle
    private let padding: CGFloat
    private let ink: Color?
    private let phase: PublicKeyPhase

    public init(_ kind: PublicKeyKind = .metal, compact: Bool = false, fillsWidth: Bool = false) {
        self.init(kind: kind, height: compact ? PublicMetric.keyCompact : PublicMetric.key,
                  label: PublicType.keyLabel, padding: compact ? 14 : 22, fillsWidth: fillsWidth)
    }

    public init(kind: PublicKeyKind = .lit, height: CGFloat, label: PublicTextStyle, padding: CGFloat = 22,
                fillsWidth: Bool = true, ink: Color? = nil, phase: PublicKeyPhase = .ready) {
        self.kind = kind
        self.height = height
        self.label = label
        self.padding = padding
        self.fillsWidth = fillsWidth
        self.ink = ink
        self.phase = phase
    }

    public func makeBody(configuration: Configuration) -> some View {
        let key = configuration.label
            .opacity(phase == .working && !fillsWidth ? 0 : 1)
            .overlay {
                if phase == .working && !fillsWidth {
                    ProgressView().controlSize(.small).tint(kind.ink).accessibilityHidden(true)
                }
            }
            .overlay(alignment: .leading) {
                if phase == .working && fillsWidth { ShutterSpinner(kind: kind).offset(x: -21) }
            }
            .padding(.horizontal, phase == .working && fillsWidth ? 21 : 0)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, padding)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .frame(height: height)
            .modifier(ShutterKey(kind: kind, height: height, label: label, ink: ink, phase: phase))
            .contentShape([.interaction, .accessibility], PublicHitArea(vertical: max(0, PublicMetric.tap - height) / 2))
        return PublicChromePressBody(label: key, isPressed: configuration.isPressed, haptic: PublicHaptics.shutter)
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
    static func publicKey(_ kind: PublicKeyKind = .metal, compact: Bool = false, fillsWidth: Bool = false) -> PublicKeyStyle {
        PublicKeyStyle(kind, compact: compact, fillsWidth: fillsWidth)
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
