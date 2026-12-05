import Foundation

enum SidebarMotion {
    static let commit: CGFloat = 0.35
    static let rearm: CGFloat = 0.30
    static let flick: CGFloat = 600
    static let overshoot: CGFloat = 60

    static func width(for screen: CGFloat) -> CGFloat {
        min(screen * 0.74, 304).rounded(.up)
    }

    static func offset(for position: CGFloat, width: CGFloat) -> CGFloat {
        guard position > width else { return max(0, position) }
        let extra = position - width
        return width + (1 - 1 / (0.55 * extra / overshoot + 1)) * overshoot
    }

    static func blurOpacity(at progress: CGFloat) -> Double {
        min(1, max(0, (progress - 0.6) / 0.4))
    }

    static func initialVelocity(_ velocity: CGFloat, from position: CGFloat, to target: CGFloat) -> Double {
        let distance = target - position
        return abs(distance) >= 1 ? velocity / distance : 0
    }
}

struct SidebarDrag {
    let wasOpen: Bool
    let width: CGFloat
    private var isArmed = true

    init(wasOpen: Bool, width: CGFloat) {
        self.wasOpen = wasOpen
        self.width = width
    }

    func position(translation: CGFloat) -> CGFloat {
        SidebarMotion.offset(for: (wasOpen ? width : 0) + translation, width: width)
    }

    mutating func crossesCommitPoint(translation: CGFloat) -> Bool {
        let travel = directed(translation) / width
        if travel <= SidebarMotion.rearm {
            isArmed = true
        } else if travel >= SidebarMotion.commit, isArmed {
            isArmed = false
            return true
        }
        return false
    }

    func opens(translation: CGFloat, velocity: CGFloat) -> Bool {
        let commits = directed(translation) / width >= SidebarMotion.commit
            || directed(velocity) >= SidebarMotion.flick
        return commits != wasOpen
    }

    private func directed(_ value: CGFloat) -> CGFloat {
        wasOpen ? -value : value
    }
}
