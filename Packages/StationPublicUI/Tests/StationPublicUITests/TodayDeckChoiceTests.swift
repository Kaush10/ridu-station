import Foundation
import StationCore
import Testing
@testable import StationDesignKit
@testable import StationPublicUI

struct TodayDeckChoiceTests {
    @Test func theLastPickedFaceSurvivesARelaunch() throws {
        let defaults = try freshDefaults()
        #expect(TodayDeckChoice(defaults: defaults).mode == .battery)
        TodayDeckChoice(defaults: defaults).choose(.pass)
        #expect(TodayDeckChoice(defaults: defaults).mode == .pass)
        TodayDeckChoice(defaults: defaults).choose(.battery)
        #expect(TodayDeckChoice(defaults: defaults).mode == .battery)
    }

    /// The pass goes missing on a failed read, an expiry or an account switch. The deck and the head show battery
    /// until it returns, on this launch or a later one.
    @Test func aMissingPassShowsBatteryWithoutForgettingTheChoice() throws {
        let now = america(12, 4, 9, 0)
        let active = try todayPassInputs(readAt: now, expiresAt: america(12, 22, 20, 0), claimed: true)
        let missing = try todayPassInputs(readAt: now, expiresAt: nil, claimed: nil)
        let defaults = try freshDefaults()
        let choice = TodayDeckChoice(defaults: defaults)
        choice.choose(.pass)
        #expect(shown(choice, in: active) == .pass)
        #expect(shown(choice, in: missing) == .battery)
        #expect(shown(choice, in: active) == .pass)

        let relaunched = TodayDeckChoice(defaults: defaults)
        #expect(shown(relaunched, in: missing) == .battery)
        #expect(shown(relaunched, in: active) == .pass)
    }

    @Test func aLinkedFaceLastsOneVisitAndIsNeverSaved() throws {
        let defaults = try freshDefaults()
        let choice = TodayDeckChoice(defaults: defaults)
        choice.choose(.pass)
        choice.show(.battery)
        #expect(choice.mode == .battery)
        #expect(TodayDeckChoice(defaults: defaults).mode == .pass)
        choice.endVisit()
        #expect(choice.mode == .pass)
    }

    /// A tap on the tab during a linked visit is a choice like any other, and the same link still works after it.
    @Test func pickingAFaceEndsTheLinkedOne() throws {
        let defaults = try freshDefaults()
        let choice = TodayDeckChoice(defaults: defaults)
        choice.show(.battery)
        choice.choose(.pass)
        #expect(choice.mode == .pass)
        #expect(TodayDeckChoice(defaults: defaults).mode == .pass)
        choice.show(.battery)
        #expect(choice.mode == .battery)
    }

    @Test func repeatedBatteryLinksTemporarilyOverrideTheChosenPass() throws {
        let choice = TodayDeckChoice(defaults: nil)
        let navigation = PublicNavigation(todayDeck: choice)
        let battery = try #require(PublicLink(url: URL(string: "ridustation://public/today?detent=medium&deck=battery")!))
        for _ in 0..<2 {
            choice.choose(.pass)
            navigation.open(battery)
            #expect(choice.mode == .battery)
            #expect(choice.chosen == .pass)
        }
        navigation.open(PublicLink(root: .today))
        #expect(choice.mode == .pass)
    }

    @Test func anUnknownSavedFaceOpensOnBattery() throws {
        let defaults = try freshDefaults()
        defaults.set("calendar", forKey: TodayDeckChoice.key)
        #expect(TodayDeckChoice(defaults: defaults).mode == .battery)
    }

    /// A fixture keeps its choice for tab visits, starts every launch on battery and leaves the real one alone.
    @Test func fixturesNeverTouchTheSavedChoice() {
        let saved = UserDefaults.standard.string(forKey: TodayDeckChoice.key)
        let fixture = TodayDeckChoice(defaults: nil)
        #expect(fixture.mode == .battery)
        fixture.choose(.pass)
        #expect(fixture.mode == .pass)
        #expect(TodayDeckChoice(defaults: nil).mode == .battery)
        #expect(UserDefaults.standard.string(forKey: TodayDeckChoice.key) == saved)
    }

    @Test func onlyFixtureAndLabLaunchesSkipSaving() {
        #expect(TodayDeckChoice.savesChoice(arguments: ["app"]))
        #expect(!TodayDeckChoice.savesChoice(arguments: ["app", "-PublicFixture", "today-pass-waiting"]))
        #expect(!TodayDeckChoice.savesChoice(arguments: ["app", "-stationState", "codex.offline"]))
        #expect(!TodayDeckChoice.savesChoice(arguments: ["app", "-visorHatchLab"]))
    }

    private func shown(_ choice: TodayDeckChoice, in inputs: PublicInputs) -> TodayDeckChoice.Mode {
        TodayAccountCards(in: inputs).mode(choice.mode)
    }

    /// Each `TodayDeckChoice` made from the same defaults stands for the next launch.
    private func freshDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "TodayDeckChoiceTests.\(UUID().uuidString)"))
    }
}
