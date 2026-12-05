import Foundation
import StationCore

#if os(iOS)
import ActivityKit

extension PublicLiveActivity: ActivityAttributes {}

@MainActor public final class PublicLiveActivityDriver {
    static let memoryKey = "StationPublic.liveActivity.memory"

    public static var systemAllows: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func sync(_ snapshot: PublicWidgetSnapshot, at now: Date, isOn: Bool) async {
        let decision = PublicLiveActivitySync.decide(
            due: PublicLiveActivityPlan.due(snapshot, at: now), running: Self.running(), memory: memory,
            isOn: isOn && Self.systemAllows)
        var remembered = decision.memory
        for step in decision.steps {
            switch step {
            case .end(let id):
                await Self.end(id)
            case .update(let id, let state):
                await Self.update(id, state)
            case .start(let state):
                do {
                    _ = try Activity.request(attributes: PublicLiveActivity(kind: state.content.kind),
                                             content: ActivityContent(state: state, staleDate: state.content.staleDate),
                                             pushType: nil)
                } catch {
                    remembered.started = nil
                }
            }
        }
        memory = remembered
    }

    /// `Activity` isn't Sendable, so each step looks its activity up again off the main actor.
    nonisolated private static func live() -> [Activity<PublicLiveActivity>] {
        Activity<PublicLiveActivity>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
    }

    nonisolated private static func running() -> [PublicLiveActivitySync.Running] {
        live().map { .init(id: $0.id, kind: $0.attributes.kind) }
    }

    nonisolated private static func update(_ id: String, _ state: PublicLiveActivity.ContentState) async {
        await live().first { $0.id == id }?.update(ActivityContent(state: state, staleDate: state.content.staleDate))
    }

    nonisolated private static func end(_ id: String) async {
        await live().first { $0.id == id }?.end(nil, dismissalPolicy: .immediate)
    }

    private var memory: PublicLiveActivitySync.Memory {
        get {
            defaults.data(forKey: Self.memoryKey)
                .flatMap { try? JSONDecoder().decode(PublicLiveActivitySync.Memory.self, from: $0) } ?? .init()
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.memoryKey)
        }
    }
}
#endif
