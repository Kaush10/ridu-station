import StationDesignKit
import SwiftUI

nonisolated enum DeckMorph {
    static let avatar: CGFloat = 44
    static let cut: CGFloat = 12
    static let cutEdge: CGFloat = 1.5
    static let stagger = 0.02
    static let staggerCap = 7

    static func progress(_ size: CGSize) -> Double {
        let span = GlassTileMetric.height - avatar
        return Double(min(1, max(0, (GlassTileMetric.height - size.height) / span)))
    }

    static func late(_ progress: Double) -> Double { min(1, max(0, (progress - 0.6) / 0.4)) }

    static func early(_ progress: Double) -> Double { min(1, max(0, progress / 0.4)) }

    static func middle(_ progress: Double) -> Double { min(1, max(0, (progress - 0.4) / 0.2)) }

    static func shown(_ progress: Double, arriving: Bool) -> Double {
        arriving ? late(progress) : 1 - early(1 - progress)
    }

    static func radius(_ progress: Double) -> CGFloat {
        PublicRadius.tile + (PublicRadius.lcd - PublicRadius.tile) * progress
    }

    static func lerp(_ from: CGPoint, _ to: CGPoint, _ progress: Double) -> CGPoint {
        let p = CGFloat(progress)
        return CGPoint(x: from.x + (to.x - from.x) * p, y: from.y + (to.y - from.y) * p)
    }

    static func lerp(_ from: CGRect, _ to: CGRect, _ progress: Double) -> CGRect {
        let p = CGFloat(progress)
        return CGRect(origin: lerp(from.origin, to.origin, progress),
                      size: CGSize(width: from.width + (to.width - from.width) * p,
                                   height: from.height + (to.height - from.height) * p))
    }

    static func delay(_ visibleIndex: Int) -> Double { Double(min(visibleIndex, staggerCap)) * stagger }

    struct Timing {
        let morph: Animation?
        let crossfade: Animation?

        init(visibleIndex: Int?, reduceMotion: Bool, pace: Double = 1) {
            if reduceMotion {
                morph = nil
                crossfade = PublicMotion.reducedToFade(PublicMotion.deckMorph, true).speed(pace)
            } else {
                morph = visibleIndex.map { PublicMotion.deckMorph.delay(DeckMorph.delay($0)).speed(pace) }
                crossfade = nil
            }
        }
    }
}

extension EnvironmentValues {
    @Entry var deckProgress = 0.0
}

nonisolated struct DeckProgressKey: LayoutValueKey {
    static let defaultValue = 0.0
}

struct DeckProgress: ViewModifier, Animatable {
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .environment(\.deckProgress, progress)
            .layoutValue(key: DeckProgressKey.self, value: progress)
    }
}

struct DeckFade: ViewModifier, Animatable {
    var progress: Double
    let arriving: Bool

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.opacity(DeckMorph.shown(progress, arriving: arriving))
    }
}
