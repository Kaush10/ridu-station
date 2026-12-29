import StationDesignKit
import SwiftUI

/// Today's choreography clock. Debug builds read `-TodayMotionSpeed 0.1` (or the `TodayMotionSpeed` default) and play
/// every deck and ceremony animation at that fraction of its speed, so a switch can be reviewed frame by frame on the
/// simulator or a phone. Release builds always run at 1.
nonisolated enum TodayMotion {
    static let speed: Double = {
        #if DEBUG
        let value = UserDefaults.standard.double(forKey: "TodayMotionSpeed")
        return value > 0 ? value : 1
        #else
        1
        #endif
    }()

    /// `animation`, slowed with its delay by the debug speed.
    static func pace(_ animation: Animation) -> Animation {
        speed == 1 ? animation : animation.speed(speed)
    }

    /// A wait in seconds, stretched by the debug speed.
    static func wait(_ seconds: Double) -> Double {
        seconds / speed
    }

    /// Sleeps for `seconds` of choreography time. Throws on cancellation.
    static func sleep(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(wait(seconds)))
    }
}

/// One element's cue: when it starts after the switch begins, and how it moves.
nonisolated struct TodayCue: Equatable, Sendable {
    var delay: Double
    var animation: Animation

    static func at(_ delay: Double, _ animation: Animation) -> TodayCue {
        TodayCue(delay: delay, animation: animation)
    }

    /// The paced animation, with its delay.
    var paced: Animation { TodayMotion.pace(animation.delay(delay)) }
}

/// How an element looks while it is away: faded, nudged, shrunk and softened. At rest it draws as itself.
nonisolated struct TodayAway: Equatable, Sendable {
    var y: CGFloat = 0
    var scale: CGFloat = 1
    var blur: CGFloat = 0
    var anchor: UnitPoint = .center
}

/// Shows or hides an element on its own cue: in on `enter`, out on `exit`, looking like `away` while hidden. Hidden
/// elements take no touches and leave the accessibility tree. Reduce Motion keeps only a short fade.
struct TodayStage: ViewModifier {
    let shown: Bool
    let away: TodayAway
    let enter: TodayCue
    let exit: TodayCue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let away = reduceMotion ? TodayAway() : away
        content
            // Blur only runs while an element is away; at radius 0 SwiftUI draws the view as itself.
            .blur(radius: shown ? 0 : away.blur)
            .scaleEffect(shown ? 1 : away.scale, anchor: away.anchor)
            .offset(y: shown ? 0 : away.y)
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
            // Both Agents faces stay mounted during a switch, even when the grade is behind the other face.
            .transformEnvironment(\.gradeLightVisible) { $0 = $0 && shown }
            .animation(reduceMotion ? TodayMotion.pace(PublicMotion.wellReduced) : shown ? enter.paced : exit.paced,
                       value: shown)
    }
}

/// Powers a CRT's picture on and off as a tube does. On: the beam draws a bright line across the middle and the picture
/// opens out of it, overexposed, then settles. Off: the picture collapses into the line, which shrinks to a dot and goes
/// out. The picture is revealed and hidden, never scaled. Reduce Motion keeps only a short fade.
struct TodayPower: ViewModifier {
    let on: Bool
    let enter: TodayCue
    let exit: TodayCue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        Group {
            if reduceMotion {
                content
                    .opacity(on ? 1 : 0)
                    .animation(TodayMotion.pace(PublicMotion.wellReduced), value: on)
            } else {
                content
                    .modifier(TodayBeam(level: on ? 1 : 0))
                    .animation(on ? enter.paced : exit.paced, value: on)
            }
        }
        .allowsHitTesting(on)
        .accessibilityHidden(!on)
    }
}

/// The tube at one moment of powering: 0 is dark, the first fifth draws the line out from a dot, the rest opens the
/// picture from that line to full height. The beam's light and the overexposure fade as the picture opens.
private struct TodayBeam: ViewModifier, Animatable {
    var level: Double

    nonisolated var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    /// The share of the power-on spent drawing the line.
    private static let line = 0.2

    func body(content: Content) -> some View {
        let level = min(max(level, 0), 1)
        let width = min(1, level / Self.line)
        let open = max(0, (level - Self.line) / (1 - Self.line))
        let light = level > 0.001 ? pow(1 - open, 1.6) : 0
        content
            .overlay { PublicColor.crtBeam.opacity(0.85 * light).allowsHitTesting(false) }
            .clipShape(TodayBeamWindow(width: width, open: open))
            .overlay {
                if light > 0.01 {
                    TodayBeamLine(width: width)
                        .opacity(light)
                        .blendMode(.plusLighter)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

/// The part of the screen the beam has opened: a band across the middle, as wide as the line has drawn and as tall as
/// the picture has opened, never thinner than the line itself.
nonisolated private struct TodayBeamWindow: Shape {
    let width: CGFloat
    let open: CGFloat

    func path(in rect: CGRect) -> Path {
        let w = rect.width * width
        let h = max(TodayBeamLine.thickness, rect.height * open)
        return Path(CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
    }
}

/// The beam's line across the middle of the screen, with its glow.
private struct TodayBeamLine: View {
    let width: CGFloat

    nonisolated static let thickness: CGFloat = 2

    var body: some View {
        GeometryReader { box in
            let w = box.size.width * width
            ZStack {
                Ellipse()
                    .fill(RadialGradient(colors: [PublicColor.crtBeam.opacity(0.6), PublicColor.crtBeam.opacity(0)],
                                         center: .center, startRadius: 0, endRadius: max(w / 2, 1)))
                    .frame(width: w, height: 28)
                Capsule()
                    .fill(PublicColor.crtBeam)
                    .frame(width: w, height: Self.thickness)
            }
            .position(x: box.size.width / 2, y: box.size.height / 2)
        }
    }
}

/// A heading's lines sinking in or lifting out. Reduce Motion keeps only a short fade.
private struct TodayHeadingStage: ViewModifier {
    let shown: Bool
    let enter: TodayCue
    let exit: TodayCue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
                .opacity(shown ? 1 : 0)
                .animation(TodayMotion.pace(PublicMotion.wellReduced), value: shown)
        } else {
            content
                .textRenderer(TodayHeadingSink(progress: shown ? 1 : 0))
                .animation(shown ? enter.paced : exit.paced, value: shown)
        }
    }
}

/// Draws a heading's lines sinking into place one after another, as the deck's other parts arrive: each line starts a
/// few points high, soft and clear, and eases down as it inks in. `progress` runs 0 to 1 over the whole heading, so the
/// driving animation is linear and each line eases on its own clock.
struct TodayHeadingSink: TextRenderer, Animatable {
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    /// How far into the heading's span each line starts after the one above it.
    static let stagger = 0.16
    static let drop: CGFloat = 10
    static let soften: CGFloat = 4

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let span = 1 - Self.stagger * Double(max(layout.count - 1, 0))
        for (index, line) in layout.enumerated() {
            let local = min(max((progress - Self.stagger * Double(index)) / span, 0), 1)
            guard local > 0 else { continue }
            let eased = 1 - pow(1 - local, 3)
            var ink = context
            ink.opacity = eased
            if eased < 1 {
                ink.translateBy(x: 0, y: -Self.drop * (1 - eased))
                ink.addFilter(.blur(radius: Self.soften * (1 - eased)))
            }
            ink.draw(line)
        }
    }
}

extension View {
    func todayStage(_ shown: Bool, away: TodayAway, enter: TodayCue, exit: TodayCue) -> some View {
        modifier(TodayStage(shown: shown, away: away, enter: enter, exit: exit))
    }

    func todayPower(_ on: Bool, enter: TodayCue, exit: TodayCue) -> some View {
        modifier(TodayPower(on: on, enter: enter, exit: exit))
    }

    /// Sinks a heading's lines in on `enter` once `shown`, and lifts them out together on `exit`.
    func todayHeadingSink(_ shown: Bool, enter: TodayCue, exit: TodayCue) -> some View {
        modifier(TodayHeadingStage(shown: shown, enter: enter, exit: exit))
    }

    /// Feathers a box's top edge into `glass` while the box is moving toward `height`, so content the edge passes over
    /// melts into the box instead of being cut by it.
    func todayEdgeFeather(height: CGFloat, glass: Color) -> some View {
        modifier(TodayEdgeFeather(travel: height, target: height, glass: glass))
    }
}

/// The feather follows the box's own animated height: its strength is the distance still to travel, so it is solid
/// for the whole sweep and fades out as the spring settles, with no clock of its own.
private struct TodayEdgeFeather: ViewModifier, Animatable {
    var travel: CGFloat
    let target: CGFloat
    let glass: Color

    static var depth: CGFloat { 34 }

    nonisolated var animatableData: CGFloat {
        get { travel }
        set { travel = newValue }
    }

    func body(content: Content) -> some View {
        let strength = min(1, abs(travel - target) / 14)
        content.overlay(alignment: .top) {
            if strength > 0.01 {
                LinearGradient(stops: [.init(color: glass, location: 0), .init(color: glass, location: 0.3),
                                       .init(color: glass.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.depth)
                    .opacity(strength)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}
