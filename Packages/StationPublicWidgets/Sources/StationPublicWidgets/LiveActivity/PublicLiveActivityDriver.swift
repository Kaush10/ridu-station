import Foundation
import StationCore

#if os(iOS)
import ActivityKit

extension PublicLiveActivity: ActivityAttributes {}

@MainActor public final class PublicLiveActivityDriver {
    static let memoryKey = "StationPublic.liveActivity.memory"

    public static var systemAllows: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    private static let queue = LiveActivitySyncQueue()
    private let defaults: UserDefaults
    private var cachedMemory: (data: Data?, value: PublicLiveActivitySync.Memory)?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func refreshRunning(_ snapshot: PublicWidgetSnapshot, at now: Date, isOn: Bool) async {
        guard !Self.running().isEmpty else { return }
        await sync(snapshot, at: now, isOn: isOn,
                   battery: defaults.object(forKey: "station.live.battery") as? Bool ?? true,
                   endgame: defaults.object(forKey: "station.live.endgame") as? Bool ?? true,
                   bonus: defaults.object(forKey: "station.live.bonus") as? Bool ?? true,
                   allowStart: false)
    }

    public func sync(_ snapshot: PublicWidgetSnapshot, at now: Date, isOn: Bool, battery: Bool, endgame: Bool, bonus: Bool,
                     allowStart: Bool = true) async {
        await Self.queue.run {
            await reconcile(snapshot, at: now, isOn: isOn, battery: battery, endgame: endgame, bonus: bonus,
                            allowStart: allowStart)
        }
    }

    private func reconcile(_ snapshot: PublicWidgetSnapshot, at now: Date, isOn: Bool, battery: Bool,
                           endgame: Bool, bonus: Bool, allowStart: Bool) async {
        let enabled = isOn && Self.systemAllows
        let running = Self.running()
        let previousMemory = memory
        if !enabled, running.isEmpty, previousMemory == .init() {
            return
        }
        let decision = PublicLiveActivitySync.decide(
            due: PublicLiveActivityPlan.due(snapshot, at: now, batteryOn: battery, endgameOn: endgame, bonusOn: bonus),
            running: running, memory: previousMemory, isOn: enabled)
        await decision.apply(previous: previousMemory, save: { self.memory = $0 }) { step in
            switch step {
            case .end(let id):
                await Self.end(id)
            case .update(let id, let state):
                await Self.update(id, state)
            case .start(let state):
                guard allowStart else { return false }
                do {
                    _ = try Activity.request(attributes: PublicLiveActivity(kind: state.content.kind),
                                             content: ActivityContent(state: state, staleDate: state.content.staleDate),
                                             pushType: nil)
                } catch {
                    return false
                }
            }
            return true
        }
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
            let raw = defaults.data(forKey: Self.memoryKey)
            if let cachedMemory, cachedMemory.data == raw { return cachedMemory.value }
            let loaded = raw
                .flatMap { try? JSONDecoder().decode(PublicLiveActivitySync.Memory.self, from: $0) } ?? .init()
            cachedMemory = (raw, loaded)
            return loaded
        }
        set {
            let encoded = try? JSONEncoder().encode(newValue)
            defaults.set(encoded, forKey: Self.memoryKey)
            cachedMemory = (encoded, newValue)
        }
    }
}
#endif

/// The host and background refresh share ActivityKit. Read running activities only after the
/// preceding update or end finishes, even when its caller was cancelled.
@MainActor final class LiveActivitySyncQueue {
    private var running = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func run(_ work: @MainActor () async -> Void) async {
        if running {
            await withCheckedContinuation { waiting.append($0) }
        }
        running = true
        if !Task.isCancelled { await work() }
        if waiting.isEmpty {
            running = false
        } else {
            waiting.removeFirst().resume()
        }
    }
}

extension PublicLiveActivitySync {
    @MainActor func apply(previous: Memory, save: (Memory) -> Void, perform: (Step) async -> Bool) async {
        var saved = previous
        var result = memory
        for step in steps {
            guard !Task.isCancelled else { return }
            // Record an app-initiated end before suspension. A superseding sync must not mistake it
            // for a swipe or assume the replacement has already started.
            if case .end = step, let started = saved.started, started.kind != result.started?.kind {
                saved = Memory(dismissed: result.dismissed)
                save(saved)
            }
            if await !perform(step) { result.started = nil }
        }
        // A completed update can change the episode even if its caller was cancelled while awaiting it.
        if result != saved { save(result) }
    }
}
