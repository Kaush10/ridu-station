import Foundation
import Observation
import StationCore

extension PublicStation {
    public var widgetFacts: PublicWidgetFacts {
        let checkIn = inputs.checkIn.flatMap { checkIn in
            inputs.uid.map { uid in
                PublicWidgetSnapshot.CheckInDay(uid: uid, gameDay: inputs.clock.day(containing: inputs.now),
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
            let gate = account == inputs.account.hoYoLABID ? inputs.gate : services.loadGate(account)
            if case .paused = gate { return profile.uid }
            return nil
        }
        return PublicWidgetFacts(feed: inputs.events?.content.events, checkIn: checkIn, gate: inputs.gate,
                                 authenticatedUIDs: authenticatedUIDs, assaultWindow: assaultWindow,
                                 pausedUIDs: pausedUIDs.isEmpty ? nil : pausedUIDs)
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
