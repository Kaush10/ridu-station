import Foundation
@testable import StationCore
import Testing

struct CodexReadTests {
    @Test func offlineDisplaysOldestVisibleReferenceInServerTime() {
        let date = Date(timeIntervalSince1970: 1_796_335_800)
        let cache = CodexReference(offline: true, catalog: date.addingTimeInterval(120), cycle: date)
        #expect(cache == .saved(date))
        #expect(CodexReference(offline: true, catalog: nil, cycle: nil) == .offline)
        #expect(CodexReference(offline: false, catalog: date, cycle: nil) == .online)
        let zone = TimeZone.gmt
        #expect(cache.drawerText(in: zone) == "Saved reference · Thu 3 Dec · 22:10")
        #expect(cache.readout(in: zone) == "OFFLINE · SAVED THU 22:10")
    }

    @Test func qingRecoveryOnlyPromisesProvenAlternatives() throws {
        let engine = CodexSearchEngine(catalog: .bundled)
        let q = CodexSearchQuery(category: .wEngines, text: "qing", tokens: [.specialty(.rupture), .rank(.b)])
        let result = engine.search(q)
        let card = try #require(result.recovery)
        #expect(card.nearMiss?.item.name == "Qingming Birdcage")
        #expect(card.tokenMatch?.item.name == "[Cinder] Cobalt")
        #expect(card.nearMiss?.action == .replaceToken(.rank(.b), with: .rank(.s)))
        #expect(card.tokenMatch?.action == .clearText("qing"))
        #expect(result.clash(for: q)?.title == "No B-rank Rupture W-Engine named “qing”")
        #expect(result.clash(for: q)?.detail == "Qingming Birdcage matches the name, but it’s S-rank. [Cinder] Cobalt is the only B-rank Rupture engine.")
    }

    @Test func retryDeduplicatesAndIgnoresStaleCompletions() throws {
        var read = CodexRead()
        #expect(read.phase == .idle)
        let firstID = read.start()
        let first = try #require(firstID)
        #expect(read.phase == .loading)
        #expect(read.start() == nil)
        #expect(read.retry() == nil)
        read.finish(first, success: false)
        #expect(read.phase == .failed(retryable: true))
        #expect(read.failureFeedback == 0)
        let secondID = read.retry()
        let second = try #require(secondID)
        read.finish(first, success: true)
        #expect(read.phase == .loading)
        read.finish(second, success: false)
        read.finish(second, success: false)
        #expect(read.failureFeedback == 1)
        let thirdID = read.retry()
        let third = try #require(thirdID)
        read.finish(third, success: true)
        #expect(read.phase == .loaded)
        #expect(read.retry() == nil)
        #expect(read.start() == nil)
        var closed = CodexRead()
        let requestID = closed.start()
        let request = try #require(requestID)
        closed.finish(request, success: false, retryable: false)
        #expect(closed.retry() == nil)
    }

    /// M12: a new resource counts its failures from zero without asking for feedback on the switch.
    @Test func aNewResourceStartsItsFailureCountWithoutFeedback() throws {
        var read = CodexRead()
        func fail(_ request: UUID?) throws { read.finish(try #require(request), success: false) }
        try fail(read.start())
        try fail(read.retry())
        #expect(read.failureFeedback == 1)
        read.reset()
        #expect(read.failureFeedback == 1)
        try fail(read.start())
        #expect(read.failureFeedback == 1)
        try fail(read.retry())
        #expect(read.failureFeedback == 2)
    }

    @MainActor @Test func relaunchPreservesCF5AndRejectsBadSessionData() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CodexListPreferences(defaults: defaults)
        let scopes: [CodexListScope] = [.agents, .bangboos] + CodexListScope.Category.allCases.map(CodexListScope.codex)
        for scope in scopes {
            #expect(store[restore: scope] == ListRestore())
            store[layout: scope] = .ledger
            store[sort: scope] = "name"
            store[restore: scope] = ListRestore(anchor: scope.layoutKey, text: "qing")
        }
        store[restore: .agents] = ListRestore(anchor: "agents.layout.agents", text: "qing", filters: .agents([.built]))
        let fresh = CodexListPreferences(defaults: try #require(UserDefaults(suiteName: suite)))
        for scope in scopes {
            #expect(fresh[layout: scope] == .ledger)
            #expect(fresh[sort: scope] == "name")
            let filters: ListRestore.Filters? = scope == .agents ? .agents([.built]) : nil
            #expect(fresh[restore: scope] == ListRestore(anchor: scope.layoutKey, text: "qing", filters: filters))
            let key = scope.layoutKey + ".restore"
            let data = try #require(defaults.data(forKey: key))
            var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            json["version"] = 99
            defaults.set(try JSONSerialization.data(withJSONObject: json), forKey: key)
            #expect(fresh[restore: scope] == ListRestore())
            defaults.set(Data([0xff]), forKey: key)
            defaults.set("mystery", forKey: scope.layoutKey)
            defaults.set(42, forKey: scope.sortKey)
            #expect(fresh[restore: scope] == ListRestore())
            #expect(fresh[layout: scope] == .gallery)
            #expect(fresh[sort: scope] == nil)
        }
    }
}
