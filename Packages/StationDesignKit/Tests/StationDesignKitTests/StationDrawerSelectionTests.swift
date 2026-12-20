import CoreGraphics
import SwiftUI
import Testing
@testable import StationDesignKit

struct StationDrawerSelectionTests {
    @Test func fittedFollowsMeasurementsWithEitherFullPreference() {
        let kind = StationDrawerKind.fitted
        let cases: [(CGFloat?, PresentationDetent)] = [
            (nil, .medium), (240, .height(240)), (312.2, .height(313)), (80, .height(160))
        ]
        for full in [false, true] {
            for (measured, expected) in cases {
                let stops = kind.detents(accessibility: false, measured: measured)
                let selected = kind.preferredDetent(accessibility: false, measured: measured, prefersFull: full)
                #expect(stops == [expected])
                #expect(selected == expected)
                #expect(stops.contains(selected))
            }
        }
    }

    private final class Choice {
        var full = false
    }

    @Test func bindingTracksPreferenceChangesAndOnlyAcceptsAvailableHeroStops() {
        let choice = Choice()
        let full = Binding(get: { choice.full }, set: { choice.full = $0 })
        let hero = StationDrawerKind.heroPeek.presentation(accessibility: false, measured: 240)
        let selection = hero.selectionBinding(full)
        #expect(selection.wrappedValue == .height(258))
        choice.full = true
        #expect(selection.wrappedValue == .large)
        choice.full = false
        #expect(selection.wrappedValue == .height(258))

        selection.wrappedValue = .large
        #expect(choice.full)
        selection.wrappedValue = .height(200)
        #expect(selection.wrappedValue == .large)
        let fitted = StationDrawerKind.fitted.presentation(accessibility: false, measured: 240)
        let fit = fitted.selectionBinding(full)
        #expect(fit.wrappedValue == .height(240))
        fit.wrappedValue = .height(240)
        #expect(choice.full)
        selection.wrappedValue = .height(258)
        #expect(!choice.full)
        let accessible = StationDrawerKind.heroPeek.presentation(accessibility: true).selectionBinding(full)
        #expect(accessible.wrappedValue == .large)
        accessible.wrappedValue = .large
        #expect(selection.wrappedValue == .height(258))
    }

    @Test func fittedLeavesAccessibilityAtItsCurrentHeightOrMedium() {
        let kind = StationDrawerKind.fitted
        for full in [false, true] {
            for measured: CGFloat? in [nil, 240] {
                let initial = kind.presentation(accessibility: false, measured: measured)
                let accessible = kind.presentation(accessibility: true, measured: measured)
                let restored = kind.presentation(accessibility: false, measured: measured, bottomSafeArea: 34)
                #expect(initial.selection(prefersFull: full) == (measured == nil ? .medium : .height(240)))
                #expect(accessible.stops == [.large])
                #expect(accessible.selection(prefersFull: full) == .large)
                #expect(restored.selection(prefersFull: full) == (measured == nil ? .medium : .height(206)))
                #expect(restored.stops.contains(restored.selection(prefersFull: full)))
            }
        }
    }

    @Test func previousFitIsOnlyAnAnimationEndpoint() {
        let kind = StationDrawerKind.fitted
        let old = PresentationDetent.height(240)
        let moving = kind.presentation(accessibility: false, measured: 320, previousFit: old)
        #expect(moving.stops == [old, .height(320)])
        #expect(moving.selection(prefersFull: false) == .height(320))
        #expect(moving.selection(prefersFull: true) == .height(320))
        let accessible = kind.presentation(accessibility: true, measured: 320, previousFit: old)
        #expect(accessible.stops == [.large])
        #expect(accessible.selection(prefersFull: false) == .large)
        let settled = kind.presentation(accessibility: false, measured: 320)
        #expect(settled.stops == [.height(320)])
        #expect(settled.selection(prefersFull: false) == .height(320))
    }

    @Test func heroDrawersKeepFullIntentAcrossResizingAndAllowReturningToTheHalf() {
        for kind in [StationDrawerKind.heroPeek, .overhang] {
            let initial = kind.presentation(accessibility: false)
            #expect(initial.selection(prefersFull: false) == .medium)
            #expect(initial.selection(prefersFull: true) == .large)
            let resized = kind.presentation(accessibility: false, measured: 600, bottomSafeArea: 34, screenHeight: 500)
            #expect(resized.stops == [.height(276), .large])
            #expect(resized.selection(prefersFull: true) == .large)
            let accessible = kind.presentation(accessibility: true, measured: 600)
            #expect(accessible.selection(prefersFull: false) == .large)
            #expect(resized.selection(prefersFull: false) == .height(276))
        }
    }

    @Test func aNonPositiveHeroCapFallsBackToMedium() {
        for kind in [StationDrawerKind.heroPeek, .overhang] {
            for inset: CGFloat in [310, 330] {
                #expect(kind.normalizedHeight(600, bottomSafeArea: inset, screenHeight: 500) == nil)
                let sheet = kind.presentation(accessibility: false, measured: 600, bottomSafeArea: inset, screenHeight: 500)
                #expect(sheet.stops == [.medium, .large])
                #expect(sheet.selection(prefersFull: false) == .medium)
                #expect(sheet.selection(prefersFull: true) == .large)
            }
            #expect(kind.normalizedHeight(600, bottomSafeArea: 309, screenHeight: 500) == 1)
        }
    }

    @Test func invalidMeasurementsNeverProduceAHeightStop() {
        for value: CGFloat in [.nan, .infinity, -.infinity, 0, -1] {
            for kind in [StationDrawerKind.fitted, .heroPeek, .overhang, .workspace] {
                #expect(kind.normalizedHeight(value) == nil)
                let stops = kind.detents(accessibility: false, measured: value)
                for full in [false, true] {
                    let selected = kind.preferredDetent(accessibility: false, measured: value, prefersFull: full)
                    #expect(stops.contains(selected))
                    #expect(selected == .medium || selected == .large)
                }
            }
        }
    }

    @Test func geometryRoundsUpOnlyWhenRepresentableAsAnInteger() {
        for value: CGFloat in [.nan, .infinity, -.infinity, .greatestFiniteMagnitude, -.greatestFiniteMagnitude,
                               CGFloat(Int.max), CGFloat(Int.min).nextDown] {
            #expect(StationDrawerKind.roundedMeasurement(value) == nil)
        }
        #expect(StationDrawerKind.roundedMeasurement(0) == 0)
        #expect(StationDrawerKind.roundedMeasurement(240) == 240)
        #expect(StationDrawerKind.roundedMeasurement(240.1) == 241)
        #expect(StationDrawerKind.roundedMeasurement(CGFloat(Int.max).nextDown) != nil)
    }
}
