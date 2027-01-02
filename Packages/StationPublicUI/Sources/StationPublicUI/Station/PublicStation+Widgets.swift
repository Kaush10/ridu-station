import Foundation
import Observation
import StationCore

extension PublicStation {
    public var widgetFacts: PublicWidgetFacts {
        let inputs = inputs
        let now = inputs.now
        let key = WidgetFactsMemo.Key(
            events: inputs.events?.content,
            checkIn: inputs.checkIn,
            uid: inputs.uid,
            region: inputs.region,
            todayDay: inputs.clock.day(containing: now),
            gate: inputs.gate,
            authenticatedUIDs: authenticatedUIDs,
            profiles: inputs.archive.profiles,
            catalog: inputs.catalog,
            assaultRevision: inputs.companion.assaultRevision,
            cachedGatesRevision: cachedGatesRevision
        )
        return widgetFactsMemo.value(for: key, now: now, inputs: inputs) {
            let checkIn = inputs.checkIn.flatMap { checkIn in
                inputs.uid.map { uid in
                    PublicWidgetSnapshot.CheckInDay(uid: uid, gameDay: key.todayDay,
                                                    signed: checkIn.signedToday)
                }
            }
            let assaultWindow = inputs.activeAssaultBrief.map {
                CatalogEndgame.Window(opens: $0.startsAt, closes: $0.endsAt)
            } ?? inputs.activeAssaultLineup.map {
                CatalogEndgame.Window(opens: $0.opens, closes: $0.closes)
            }
            let pausedUIDs = inputs.archive.profiles.all.compactMap { profile -> GameUID? in
                guard let account = profile.linkedAccount, authenticatedUIDs.contains(profile.uid) else { return nil }
                let gate = self.gate(for: account)
                if case .paused = gate { return profile.uid }
                return nil
            }
            return PublicWidgetFacts(feed: inputs.events?.content.events, checkIn: checkIn, gate: inputs.gate,
                                     authenticatedUIDs: authenticatedUIDs, assaultWindow: assaultWindow,
                                     pausedUIDs: pausedUIDs.isEmpty ? nil : pausedUIDs)
        }
    }

    public func publishWidgetFacts() async {
        guard let store else { return }
        let profiles = inputs.archive.profiles
        do {
            try await store.setWidgetFacts(widgetFacts, for: profiles)
        } catch {
            StationLog.record(.store(.widgetSnapshotWriteFailed))
        }
        let written = await store.widget
        if written != widgetSnapshot { widgetSnapshot = written }
    }

    func publishWidgetFactsWhenTheyChange() {
        let changes = Observations { @MainActor [weak self] in
            self.map { WidgetInputs(profiles: $0.inputs.archive.profiles, facts: $0.widgetFacts) }
        }
        Task { [weak self] in
            var published: WidgetInputs?
            for await next in changes {
                guard let self, let next else { return }
                guard next != published else { continue }
                published = next
                await publishWidgetFacts()
            }
        }
    }
}

private struct WidgetInputs: Equatable, Sendable {
    let profiles: PublicProfiles
    let facts: PublicWidgetFacts
}

@MainActor final class WidgetFactsMemo {
    struct Key: Equatable {
        let events: PublicEventsFeedClient.Snapshot?
        let checkIn: CheckIn?
        let uid: GameUID?
        let region: ServerRegion
        let todayDay: GameDay
        let gate: HoYoLABReadGate
        let authenticatedUIDs: [GameUID]
        let profiles: PublicProfiles
        let catalog: PublicCatalog
        let assaultRevision: UInt64
        let cachedGatesRevision: UInt64
    }

    private var cached: (key: Key, validFrom: Date, validUntil: Date, facts: PublicWidgetFacts)?

    func value(for key: Key, now: Date, inputs: PublicInputs, build: () -> PublicWidgetFacts) -> PublicWidgetFacts {
        if let cached, cached.key == key, now >= cached.validFrom, now < cached.validUntil {
            return cached.facts
        }
        let facts = build()
        let (vf, vu) = Self.validityWindow(for: inputs, now: now)
        cached = (key, vf, vu, facts)
        return facts
    }

    private static func validityWindow(for inputs: PublicInputs, now: Date) -> (Date, Date) {
        var validFrom = Date.distantPast
        var validUntil = Date.distantFuture
        @inline(__always) func bound(_ date: Date) {
            if date <= now {
                if date > validFrom { validFrom = date }
            } else if date < validUntil {
                validUntil = date
            }
        }
        if let brief = inputs.companion.currentAssaultBrief {
            bound(brief.startsAt); bound(brief.endsAt)
        }
        for brief in inputs.companion.recentAssaultBriefs {
            bound(brief.startsAt); bound(brief.endsAt)
        }
        for lineup in inputs.catalog.endgame.assaultLineups {
            bound(lineup.opens); bound(lineup.closes)
        }
        for lineup in PublicCatalog.bundled.endgame.assaultLineups {
            bound(lineup.opens); bound(lineup.closes)
        }
        return (validFrom, validUntil)
    }
}
