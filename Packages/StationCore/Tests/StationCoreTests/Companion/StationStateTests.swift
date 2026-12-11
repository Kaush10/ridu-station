import Foundation
@testable import StationCore
import Testing

struct StationStateTests {
    @Test func firstReadNeverReplacesSavedAgents() {
        typealias Roster = AgentsLoadState.Roster
        #expect(Roster(source: .none, linked: false, reading: false) == .coldStart)
        #expect(Roster(source: .none, linked: true, reading: true) == .firstRead)
        #expect(Roster(source: .showcase, linked: true, reading: true) == .showcase)
        #expect(Roster(source: .hoyolab, linked: true, reading: true) == .owned)
        #expect(Roster(source: .none, linked: true, reading: false, error: .offline) == .failed(.offline))
        #expect(Roster(source: .showcase, linked: false, reading: false, empty: true) == .emptyShowcase)
        #expect(Roster(source: .hoyolab, linked: true, reading: false, empty: true) == .emptyRoster)
    }

    @Test func buildReadKeepsGradeIndependentOfEmptyEngineSlot() {
        typealias Build = AgentsLoadState.Build
        #expect(Build(grade: nil, engine: nil, error: .decodeError) == .failed(.decodeError))
        #expect(Build(grade: nil, engine: nil, error: .cancelled) == .kit)
        let partial = BuildGrade.unbuilt(discCount: 3, agentLevel: 60)
        #expect(Build(grade: partial, engine: nil) == .loaded(partial, engine: nil))
        #expect(Build(grade: .ungraded([:]), engine: nil) == .loaded(.ungraded([:]), engine: nil))
    }

}
