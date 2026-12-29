import Foundation
#if os(iOS)
import StationDesignKit
import SwiftUI
import UIKit
#endif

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

    static func initialVelocity(_ velocity: CGFloat, from position: CGFloat, to target: CGFloat) -> Double {
        let distance = target - position
        return abs(distance) >= 1 ? velocity / distance : 0
    }
}

enum SidebarSwipe {
    case opening, closing

    init?(isOpen: Bool, canOpenFromEdge: Bool, startX: CGFloat) {
        guard isOpen || (canOpenFromEdge && startX <= 28) else { return nil }
        self = isOpen ? .closing : .opening
    }

    func accepts(_ direction: CGPoint) -> Bool {
        abs(direction.x) > abs(direction.y) && (self == .closing || direction.x > 0)
    }
}

final class SidebarDrag {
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

    func crossesCommitPoint(translation: CGFloat) -> Bool {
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

#if os(iOS)
@MainActor
@Observable
final class SidebarMotionModel: PublicHeadCover {
    private(set) var offset: CGFloat?
    private(set) var isOpen: Bool
    private(set) var isSettling = false
    private var drag: SidebarDrag?

    @ObservationIgnored private var width: CGFloat = 0
    @ObservationIgnored private var reduceMotion = false
    @ObservationIgnored private var externalIsOpen: Binding<Bool>?
    @ObservationIgnored private var targetOpen = false
    @ObservationIgnored private var pendingExternalOpen: Bool?
    @ObservationIgnored private var dragInterval: StationPerf.Interval?

    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let selection = UISelectionFeedbackGenerator()

    var presentsSidebar: Bool { isOpen || isSettling || drag != nil }
    var coversPage: Bool { presentsSidebar }
    var canInteractWithSidebar: Bool { isOpen && !isSettling && drag == nil }

    @ObservationIgnored private(set) lazy var actions = StationShellActions(
        status: { [weak self] in (self?.isOpen ?? false, self?.presentsSidebar ?? false) },
        open: { [weak self] tap in self?.settle(open: true, tap: tap) },
        close: { [weak self] tap in self?.settle(open: false, tap: tap) },
        select: { [weak self] changed, action in
            guard let self, canInteractWithSidebar else { return }
            if changed { selection.selectionChanged() }
            action()
            settle(open: false, tap: !changed)
        },
        closeAndPerform: { [weak self] action in self?.settle(open: false, completion: action) },
        prepareTap: { [weak self] in self?.soft.prepare() },
        prepareSelection: { [weak self] in self?.selection.prepare() }
    )

    init(isOpen: Bool) {
        self.isOpen = isOpen
    }

    func position(for width: CGFloat) -> CGFloat {
        offset ?? (isOpen ? width : 0)
    }

    func progress(for width: CGFloat) -> CGFloat {
        min(1, max(0, position(for: width) / max(1, width)))
    }

    func layout(width: CGFloat, reduceMotion: Bool, externalIsOpen: Binding<Bool>?) {
        self.width = width
        self.reduceMotion = reduceMotion
        self.externalIsOpen = externalIsOpen
        if !isSettling && drag == nil { offset = isOpen ? width : 0 }
    }

    func externalOpenChanged(_ requested: Bool) {
        guard requested != isOpen else { return }
        if isSettling {
            if requested != targetOpen { pendingExternalOpen = requested }
        } else if drag == nil {
            settle(open: requested)
        }
    }

    func updateDrag(translation: CGFloat) {
        guard !isSettling else { return }
        if drag == nil {
            dragInterval = StationPerf.begin("Sidebar.drag")
            rigid.prepare()
            drag = SidebarDrag(wasOpen: isOpen, width: width)
        }
        guard let drag else { return }
        offset = drag.position(translation: translation)
        if drag.crossesCommitPoint(translation: translation) {
            rigid.impactOccurred(intensity: 0.55)
            rigid.prepare()
        }
    }

    func endDrag(translation: CGFloat, velocity: CGFloat) {
        guard let drag else { return }
        let open = drag.opens(translation: translation, velocity: velocity)
        finishDrag(open: open, velocity: velocity)
    }

    func cancelDrag() {
        guard let drag else { return }
        finishDrag(open: drag.wasOpen, velocity: 0)
    }

    private func finishDrag(open: Bool, velocity: CGFloat) {
        dragInterval?.end()
        dragInterval = nil
        settle(open: open, velocity: velocity)
        drag = nil
    }

    private func settle(open: Bool, velocity: CGFloat = 0, tap: Bool = false,
                        completion: (() -> Void)? = nil) {
        guard !isSettling else { return }
        let interval = StationPerf.begin("StationShell.settle")
        targetOpen = open
        if tap { soft.impactOccurred(intensity: 0.4) }

        let target = open ? width : 0
        let speed = SidebarMotion.initialVelocity(velocity, from: position(for: width), to: target)
        let animation: Animation = if reduceMotion {
            PublicMotion.sidebarReduced
        } else if speed != 0 {
            .interpolatingSpring(PublicMotion.sidebarSpring, initialVelocity: speed)
        } else {
            PublicMotion.sidebarSnap
        }
        isSettling = true
        withAnimation(animation, completionCriteria: .removed) {
            offset = target
        } completion: { [self] in
            interval?.end()
            offset = open ? width : 0
            isOpen = open
            if let externalIsOpen, externalIsOpen.wrappedValue != open {
                externalIsOpen.wrappedValue = open
            }
            isSettling = false
            completion?()
            if let pending = pendingExternalOpen {
                pendingExternalOpen = nil
                if pending != isOpen { settle(open: pending) }
            }
        }
    }
}
#endif
