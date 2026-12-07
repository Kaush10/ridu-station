import SwiftUI
import Testing
@testable import StationDesignKit

struct KitTodayTests {
    private func rgba(_ color: Color) -> UInt32 {
        let resolved = color.resolve(in: EnvironmentValues())
        func byte(_ value: Float) -> UInt32 { UInt32(max(0, min(255, (Double(value) * 255).rounded()))) }
        return byte(resolved.red) << 24 | byte(resolved.green) << 16 | byte(resolved.blue) << 8 | byte(resolved.opacity)
    }

    private func rgb(_ color: Color) -> UInt32 { rgba(color) >> 8 }

    // MARK: Tokens

    @Test func eachA1EdgeIsItsInkSeventyPercentOfTheWayToWhite() {
        let pairs: [(Color, Color, UInt32)] = [
            (PublicColor.a1Green, PublicColor.a1GreenEdge, 0x96F6A6), (PublicColor.a1Amber, PublicColor.a1AmberEdge, 0xFFC966),
            (PublicColor.a1Cobalt, PublicColor.a1CobaltEdge, 0x8AB2FF), (PublicColor.a1Crimson, PublicColor.a1CrimsonEdge, 0xFF8C96),
        ]
        for (ink, edge, hex) in pairs {
            #expect(rgb(ink) == hex)
            for shift in [16, 8, 0] as [UInt32] {
                let channel = Double((hex >> shift) & 255)
                let expected = (channel * 0.3 + 255 * 0.7).rounded()
                #expect(abs(Double((rgb(edge) >> shift) & 255) - expected) <= 1)
            }
        }
    }

    @Test func cobaltIsHandSetInTheDrawerOnly() {
        let cobalt = BatteryChamberReading.State.cobalt.lampTone
        #expect(rgb(cobalt.drawerTop) == 0x396FF0)
        #expect(rgb(cobalt.drawerBase) == 0x1C2ED2)
        #expect(rgba(cobalt.drawerDot) == 0x396FF0FF)
        #expect(rgba(cobalt.drawerRing) == 0x252F72FF)
        #expect(rgb(cobalt.drawerAccent) == 0x396FF0)
        #expect(rgb(cobalt.ink) == 0x8AB2FF)
        #expect(rgb(cobalt.drawerEdge) == 0xBBC0F2)
    }

    @Test func theOtherDrawerDotsAreTheirBaseInEightyFiveInARingOfEighteen() {
        let expected: [(BatteryChamberReading.State, UInt32, UInt32, UInt32)] = [
            (.green, 0x4DC55C, 0x6DD776, 0x96F6A6), (.amber, 0xECAE3A, 0xFDC260, 0xFFC966), (.crimson, 0xE75A66, 0xF7737B, 0xFF8C96),
        ]
        for (state, base, top, ink) in expected {
            let tone = state.lampTone
            #expect(rgb(tone.drawerBase) == base)
            #expect(rgb(tone.drawerTop) == top)
            #expect(rgb(tone.ink) == ink)
            #expect(rgba(tone.drawerDot) == base << 8 | 0xD9)
            #expect(rgba(tone.drawerRing) == base << 8 | 0x2E)
        }
    }

    @Test func todayWaitingAmberIsItsOwnInk() {
        #expect(rgb(PublicColor.waitingAmber) == 0xFFB21A)
        #expect(rgb(PublicColor.passAmber) == 0xFFC24A)
        #expect(rgb(PublicColor.engageRim) == rgb(PublicColor.batteryGreenEdge))
        #expect(rgba(PublicColor.headDailyBloom) == 0xA6FF9E73)
    }

    @Test func inkLevelsShipAsTheirAlphaBytes() {
        let levels: [(Double, UInt32)] = [
            (PublicInkLevel.drawerDot, 0xD9), (PublicInkLevel.lit, 0xD1), (PublicInkLevel.trailing, 0xB8),
            (PublicInkLevel.label, 0x8F), (PublicInkLevel.ring, 0x29), (PublicInkLevel.ghost, 0x12),
            (PublicInkLevel.glassWash, 0x07),
        ]
        for (level, byte) in levels {
            #expect(rgba(PublicColor.a1Green.opacity(level)) & 0xFF == byte)
        }
    }

    // MARK: chrome.*

    @Test func aChromeChipIsAFaceWithARimAboveAndAWallBelowInsideAKeyline() {
        let chip = PublicSurface.chrome(.satin, shape: .rounded(7))
        #expect(chip.shadows.map(\.y) == [-1, 1, -1, 1])
        #expect(chip.shadows.map(\.spread) == [0, 0, 1, 1])
        #expect(chip.shadows.allSatisfy { !$0.inset && $0.blur == 0 })
        #expect(rgb(chip.shadows[0].color) == 0xECEEF2)
        #expect(rgb(chip.shadows[1].color) == 0x4B5364)
        #expect(rgb(chip.shadows[2].color) == 0x050507)
        guard case .linear(180, let stops) = chip.paints.first else { Issue.record("no face"); return }
        #expect(stops.map(\.location) == [0, 0.7, 0.7, 1])
        #expect(stops.map { rgb($0.color) } == [0xD2D6DE, 0xD2D6DE, 0xC2C6D4, 0xC2C6D4])
        #expect(chip.paints.count == 1)
    }

    @Test func onlyPolishedShinesAndStandsTwo() {
        let polished = PublicSurface.chrome(.polished, shape: .rounded(7), keyline: false)
        #expect(polished.paints.last == .glint)
        #expect(polished.shadows.map(\.y) == [-1, 2])
        #expect(PublicSurface.chrome(.polished, shape: .rounded(2), glint: false).paints.count == 1)
        #expect(PublicSurface.chrome(.graphite, shape: .rounded(7), lift: 2).shadows.map(\.y) == [-1, 2, -1, 2])
        #expect(!PublicSurface.chrome(.graphite, shape: .rounded(7)).paints.contains(.glint))
        #expect(PublicChromeFinish.allCases.filter(\.shines) == [.polished])
    }

    @Test func theParkedGlintOnA36By29FaceLandsOnSpecTodaysStops() {
        let rect = CGRect(x: 0, y: 0, width: 36, height: 29)
        let line = PublicDraw.gradientLine(angle: 115, in: rect)
        let length = hypot(line.end.x - line.start.x, line.end.y - line.start.y)
        let stops = PublicDraw.glintStops(center: 0.26 * length, unit: 29, length: length)
        let edges = stride(from: 1, to: stops.count - 1, by: 2).map { stops[$0].location }
        for (edge, css) in zip(edges, [0.16, 0.20, 0.31, 0.35, 0.38]) {
            #expect(abs(edge - css) < 0.006)
        }
        #expect(stops.map { rgba($0.color) }[2...9] == [0xCFE2F7FF, 0xCFE2F7FF, 0xFFFFFFFF, 0xFFFFFFFF,
                                                         0xBEC1D6FF, 0xBEC1D6FF, 0xFFFFFFFF, 0xFFFFFFFF])
    }

    @Test(arguments: [("12,960", 1), ("+90", 1), ("17,450", 3), ("111", 0), ("—", nil)] as [(String, Int?)])
    func aFigureParksItsGlintOnItsFirstDigitThatIsNotAOneOrSeven(figure: String, glyph: Int?) {
        #expect(PublicChromeFinish.parkedGlyph(in: figure) == glyph)
    }

    @Test func theUnobservedBarIsAnOutlineWithNoFill() {
        let bar = PublicSurface.chromeSlotBar()
        #expect(bar.paints.isEmpty)
        #expect(bar.shadows.count == 1 && bar.shadows[0].inset && bar.shadows[0].spread == 1)
        #expect(rgb(bar.shadows[0].color) == 0x3A3A3E)
    }

    // MARK: Motion

    @Test func theModeSwitchAndRetunedPassSpringsMatchSpecMotion() {
        #expect(PublicMotion.passSnapSpring == Spring(response: 0.38, dampingRatio: 0.72))
        #expect(PublicMotion.passLatchSpring == Spring(response: 0.34, dampingRatio: 0.66))
        #expect(PublicMotion.passShootSpring == Spring(response: 0.30, dampingRatio: 0.80))
        #expect(PublicMotion.tabSnapSpring == Spring(response: 0.24, dampingRatio: 0.80))
        #expect(PublicMotion.ticketDrop == Animation.timingCurve(0.5, 0, 0.75, 0.55, duration: 0.11))
        #expect(PublicMotion.passReduced == Animation.easeInOut(duration: 0.2))
        #expect(PublicHaptics.engageCheckpoint == SensoryFeedback.impact(flexibility: .rigid, intensity: 0.6))
    }

    @Test(arguments: [PublicImpulse.medalPop, .labelHop, .chipPop])
    func anImpulseTopsOutAtItsPeakAndComesHome(impulse: PublicImpulse) {
        let samples = stride(from: 0.0, through: 1.5, by: 1.0 / 2_000).map {
            impulse.spring.value(target: 0.0, initialVelocity: impulse.startVelocity, time: $0)
        }
        #expect(abs(samples.max()! - impulse.peak) / impulse.peak < 0.01)
        #expect(abs(samples.last!) < impulse.peak * 0.01)
    }

    // MARK: Head LCD

    @Test(arguments: [(128, 12, 10), (218, 21, 10), (121, 12, 2), (120, 12, nil), (0, 0, nil), (9, 0, 11)]
          as [(Int, Int, CGFloat?)])
    func meterALightsATenthPerBarAndRoundsTheNext(value: Int, lit: Int, partial: CGFloat?) {
        let meter = PublicHeadMeter(value: value, capped: false)
        #expect(meter.lit == lit)
        #expect(meter.partialHeight == partial)
        #expect(meter.showsGhost)
    }

    @Test func atCapEveryBarIsLitWithNoGhost() {
        let meter = PublicHeadMeter(value: 240, capped: true)
        #expect(meter.lit == 24 && meter.partialHeight == nil && !meter.showsGhost)
    }

    @Test func meterAIsSixBarChambersNinetyWide() {
        #expect((0..<6).map(PublicHeadMeter.barX) == [0, 3.5, 7, 10.5, 14, 17.5])
        #expect(PublicHeadMeter.barX(6) == 23.5)
        #expect(PublicHeadMeter.barX(23) + PublicHeadMeter.barWidth == PublicHeadMeter.width)
    }

    @Test func theHeadReadsBothStatesAndKeepsTheBatteryLip() {
        let history: [PublicHeadTodayStatus.Day] = [.partial, .full, .full, .milestone, .full, .full, .partial, .full,
                                                    .full, .unobserved, .inProgress]
        let capped = BatteryChamberReading(cappedWith: .init(secondsSinceFull: 3_600, gainedSinceCap: 24))
        let battery = PublicHeadTodayStatus(mode: .battery, reading: capped, fact: "BACKUP +24 EST", history: history,
                                            dailiesDone: 9, lip: .cobalt)
        #expect(battery.history.count == 10)
        #expect(battery.dailiesDone == 4)
        #expect(PublicHeadReadout.today(battery).lip == .cobalt)
        #expect(battery.accessibilityValue == "backup +24 est. Last 10 days: 6 full, 1 partial, 1 milestone. Today in progress.")

        let pass = PublicHeadTodayStatus(mode: .pass, reading: capped, fact: "", history: [], dailiesDone: 1, lip: .cobalt)
        #expect(pass.backupGain == 24)
        #expect(pass.accessibilityValue == "240 of 240, backup +24. 1 of 4 dailies done.")

        let charging = PublicHeadTodayStatus(mode: .pass, reading: .init(charging: 128, secondsToFull: 30_000), fact: "",
                                             history: [], dailiesDone: 2, lip: .green)
        #expect(charging.backupGain == nil)
        #expect(charging.accessibilityValue == "128 of 240. 2 of 4 dailies done.")
    }
}
