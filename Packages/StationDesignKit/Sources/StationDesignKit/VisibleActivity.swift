import SwiftUI

/// Limits work to the visible part of an active scene. Clocks keep their cadence under Reduce Motion.
public struct VisibleActivity<Content: View>: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var inViewport = false
    private let respectsReduceMotion: Bool
    private let checksBothScrollAxes: Bool
    private let pausesWhileScrolling: Bool
    private let content: (Bool) -> Content

    public init(respectsReduceMotion: Bool = true, pausesWhileScrolling: Bool = false,
                @ViewBuilder content: @escaping (Bool) -> Content) {
        self.init(respectsReduceMotion: respectsReduceMotion, checksBothScrollAxes: false,
                  pausesWhileScrolling: pausesWhileScrolling, content: content)
    }

    init(respectsReduceMotion: Bool = true, checksBothScrollAxes: Bool, pausesWhileScrolling: Bool = false,
         @ViewBuilder content: @escaping (Bool) -> Content) {
        self.respectsReduceMotion = respectsReduceMotion
        self.checksBothScrollAxes = checksBothScrollAxes
        self.pausesWhileScrolling = pausesWhileScrolling
        self.content = content
    }

    public var body: some View {
        let checksBothScrollAxes = checksBothScrollAxes
        let baseRunning = Self.runs(appeared: appeared, inViewport: inViewport, phase: phase, reduceMotion: reduceMotion,
                                    respectsReduceMotion: respectsReduceMotion)
        Group {
            if pausesWhileScrolling {
                ScrollPausedActivity(baseRunning: baseRunning, content: content)
            } else {
                content(baseRunning)
            }
        }
            .onGeometryChange(for: Bool.self) { proxy in
                if checksBothScrollAxes {
                    VisibleActivityGeometry.intersectsViewport(proxy.bounds(of: .scrollView(axis: .vertical)), size: proxy.size)
                        && VisibleActivityGeometry.intersectsViewport(proxy.bounds(of: .scrollView(axis: .horizontal)), size: proxy.size)
                } else {
                    VisibleActivityGeometry.intersectsViewport(proxy.bounds(of: .scrollView), size: proxy.size)
                }
            } action: { inViewport = $0 }
            .onAppear { appeared = true }
            .onDisappear { appeared = false }
    }

    nonisolated static func intersectsViewport(_ viewport: CGRect?, size: CGSize) -> Bool {
        VisibleActivityGeometry.intersectsViewport(viewport, size: size)
    }

    static func runs(appeared: Bool, inViewport: Bool, phase: ScenePhase, reduceMotion: Bool,
                     respectsReduceMotion: Bool = true) -> Bool {
        appeared && inViewport && phase == .active && !(reduceMotion && respectsReduceMotion)
    }
}

private struct ScrollPausedActivity<Content: View>: View {
    let baseRunning: Bool
    let content: (Bool) -> Content
    @Environment(\.oledScrollStates) private var scrollStates

    var body: some View {
        let scrolling = scrollStates.contains(where: \.active)
        content(baseRunning && !scrolling)
    }
}

private enum VisibleActivityGeometry {
    nonisolated static func intersectsViewport(_ viewport: CGRect?, size: CGSize) -> Bool {
        guard size.isDrawableSize else { return false }
        guard let viewport else { return true }
        guard viewport.isDrawableRect else { return false }
        let bounds = CGRect(origin: .zero, size: size)
        let overlap = bounds.intersection(viewport)
        return overlap.width > 0 && overlap.height > 0
    }
}
