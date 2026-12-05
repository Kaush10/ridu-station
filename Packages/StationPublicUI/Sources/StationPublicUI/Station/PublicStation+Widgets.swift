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
        return PublicWidgetFacts(feed: inputs.events?.content.events, checkIn: checkIn, gate: inputs.gate,
                                 authenticatedUIDs: authenticatedUIDs)
    }

    public func publishWidgetFacts() async {
        guard let store else { return }
        do {
            try await store.setWidgetFacts(widgetFacts)
        } catch {
            writeError = error
        }
        let written = await store.widget
        if written != widgetSnapshot { widgetSnapshot = written }
    }

    func publishWidgetFactsWhenTheyChange() {
        let changes = Observations { @MainActor [weak self] in
            self.map { WidgetInputs(archive: $0.inputs.archive, facts: $0.widgetFacts) }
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
    let archive: PublicArchive
    let facts: PublicWidgetFacts
}
