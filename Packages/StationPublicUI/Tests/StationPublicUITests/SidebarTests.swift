import CoreGraphics
import Foundation
import StationCore
import SwiftUI
import Testing
#if os(iOS)
import UIKit
#endif
@testable import StationPublicUI

@MainActor
struct SidebarTests {
    @Test func sidebarIncludesAllSixRootsInLockedOrderWithNoFactOnCodex() {
        let roots = PublicRoot.allCases
        #expect(roots.count == 6)
        #expect(roots.map(\.rawValue) == ["today", "events", "endgame", "agents", "pulls", "codex"])
        #expect(roots.map(\.title) == ["Today", "Events", "Endgame", "Agents", "Pulls", "Codex"])
        #expect(PublicRoot.codex.symbol == "book.closed")
        let inputs = PublicInputs(now: Date(timeIntervalSince1970: 0))
        #expect(PublicRoot.codex.sidebarFact(inputs) == nil)
    }

    @Test(arguments: [(375.0, 278.0), (393.0, 291.0), (402.0, 298.0), (440.0, 304.0), (768.0, 304.0)])
    func compactWidth(screen: CGFloat, width: CGFloat) {
        #expect(SidebarMotion.width(for: screen) == width)
    }

    @Test func tracksTheFingerAndBoundsBothEdges() {
        let drag = SidebarDrag(wasOpen: false, width: 300)
        #expect(drag.position(translation: -80) == 0)
        #expect(drag.position(translation: 164) == 164)
        #expect(drag.position(translation: 300) == 300)
        #expect(abs(drag.position(translation: 360) - 321.290_322_58) < 0.000_001)
        #expect(drag.position(translation: 1_000_000) <= 360)

        let closing = SidebarDrag(wasOpen: true, width: 300)
        #expect(closing.position(translation: -120) == 180)
        #expect(closing.position(translation: -360) == 0)
    }

    @Test func commitsWithTravelOrAnInDirectionFlick() {
        let opening = SidebarDrag(wasOpen: false, width: 300)
        #expect(!opening.opens(translation: 104, velocity: 599))
        #expect(opening.opens(translation: 105, velocity: -600))
        #expect(opening.opens(translation: 40, velocity: 600))
        #expect(!opening.opens(translation: 40, velocity: -600))

        let closing = SidebarDrag(wasOpen: true, width: 300)
        #expect(closing.opens(translation: -104, velocity: -599))
        #expect(!closing.opens(translation: -105, velocity: 600))
        #expect(!closing.opens(translation: -40, velocity: -600))
        #expect(closing.opens(translation: -40, velocity: 600))
        #expect(SidebarMotion.initialVelocity(-600, from: 200, to: 0) == 3)
    }

    @Test(arguments: [false, true])
    func hapticRearmsOnlyAfterFivePercentBacktrack(wasOpen: Bool) {
        var drag = SidebarDrag(wasOpen: wasOpen, width: 300)
        let direction: CGFloat = wasOpen ? -1 : 1
        let crossings = [104, 105, 104, 107, 91, 106, 90, 106].map {
            drag.crossesCommitPoint(translation: direction * CGFloat($0))
        }
        #expect(crossings == [false, true, false, false, false, false, false, true])
    }

    @Test func theCachedBlurFadesInOverTheLastFortyPercent() {
        #expect(SidebarMotion.blurOpacity(at: 0.59) == 0)
        #expect(SidebarMotion.blurOpacity(at: 0.6) == 0)
        #expect(abs(SidebarMotion.blurOpacity(at: 0.8) - 0.5) < 0.000_001)
        #expect(SidebarMotion.blurOpacity(at: 1) == 1)
        #expect(SidebarMotion.blurOpacity(at: 1.1) == 1)
    }

    @Test func footerProjectsChargeAndFillsChambersLeftToRight() {
        let locale = Locale(identifier: "en_US")
        let now = Date(timeIntervalSince1970: 0)
        let common = BatteryReading(current: 182, max: 240, fullAt: now.addingTimeInterval(20_880),
                                    provenance: .live(readAt: now))
        let green = SidebarBattery(common, now: now)
        #expect(green.state == .green)
        #expect(!green.state.usesAccentTiming)
        #expect(abs(green.chambers[3] - 1.0 / 30) < 0.000_001)
        #expect(green.chambers.prefix(3) == [1, 1, 1])
        #expect(green.countDetail == " / 240")
        #expect(green.timing == .forecast(common.fullAt))
        #expect(!green.state.usesBackupIcon)

        let amber = SidebarBattery(common, now: common.fullAt.addingTimeInterval(-14_400))
        #expect(amber.current == 200)
        #expect(amber.state == .amber)
        #expect(amber.state.usesAccentTiming)
        #expect(amber.timing == .countdown(14_400))
        #expect(amber.timing.text(locale: locale, timeZone: .gmt) == "Full in 4h")
        let nearCap = SidebarBattery(common, now: common.fullAt.addingTimeInterval(-7_920))
        #expect(nearCap.timing.text(locale: locale, timeZone: .gmt) == "Full in 2h 12m")
        let underOneHour = SidebarBattery(common, now: common.fullAt.addingTimeInterval(-2_880))
        #expect(underOneHour.timing.text(locale: locale, timeZone: .gmt) == "Full in 48m")
        let underFourHours = BatteryReading(current: 170, max: 210, fullAt: now.addingTimeInterval(14_399),
                                            provenance: .live(readAt: now))
        #expect(SidebarBattery(underFourHours, now: now).state == .amber)

        let shortCap = SidebarBattery(common, now: common.fullAt.addingTimeInterval(48 * 60))
        #expect(shortCap.timing.text(locale: locale, timeZone: .gmt) == "Full 48m")
        let cobalt = SidebarBattery(common, now: common.fullAt.addingTimeInterval(7 * 3600 + 12 * 60))
        #expect(cobalt.state == .cobalt)
        #expect(cobalt.state.usesAccentTiming)
        #expect(cobalt.chambers == [1, 1, 1, 1])
        #expect(cobalt.estimateDetail == "+24 est.")
        #expect(cobalt.countDetail == " · +24 est.")
        #expect(cobalt.state.usesBackupIcon)
        #expect(cobalt.timing.text(locale: locale, timeZone: .gmt) == "Full 7h 12m")

        let boundary = common.fullAt.addingTimeInterval(48 * 3600)
        #expect(SidebarBattery(common, now: boundary).state == .cobalt)
        let crimsonElapsed: TimeInterval = 52 * 3600 + 15 * 60
        let crimson = SidebarBattery(common, now: common.fullAt.addingTimeInterval(crimsonElapsed))
        #expect(crimson.state == .crimson)
        #expect(crimson.state.usesAccentTiming)
        #expect(crimson.state.usesBackupIcon)
        #expect(crimson.timing == .full(crimsonElapsed))
        #expect(crimson.timing.text(locale: locale, timeZone: .gmt) == "Full 52h")
    }

    @Test func theFirstFullReadingShowsNoInventedElapsedTimeOrOverflow() {
        let now = Date(timeIntervalSince1970: 0)
        let reading = BatteryReading(current: 240, max: 240, fullAt: now, provenance: .live(readAt: now))
        let footer = SidebarBattery(reading, now: now)
        #expect(footer.state == .cobalt)
        #expect(footer.estimate == nil)
        #expect(footer.timing == .full(nil))
    }

    @Test func customDestinationsSectionsAndFooterInjectIntoSidebarPanel() {
        enum HostDestination: String, @MainActor StationShellDestination {
            case console, logs, today

            var id: String { rawValue }
            var title: String {
                switch self {
                case .console: "Console"
                case .logs: "Logs"
                case .today: "Today"
                }
            }
            var symbol: String {
                switch self {
                case .console: "terminal"
                case .logs: "list.bullet.rectangle"
                case .today: "sun.max"
                }
            }
            var rootView: some View { Text(title) }
            func sidebarFact(_ inputs: PublicInputs) -> StationShellFact? {
                self == .console ? StationShellFact(value: "Live", tone: .quiet) : nil
            }
        }

        let explicit = StationShellSection(id: "host", title: "Tools", destinations: [HostDestination.console, .logs])
        let untitled = StationShellSection(destinations: [HostDestination.today])
        let empty = StationShellSection<HostDestination>(id: "empty", title: "Hidden", destinations: [])

        #expect(explicit.id == "host")
        #expect(untitled.id == "today")

        let panel = SidebarPanel(
            selection: HostDestination.console,
            sections: [empty, explicit, untitled],
            inputs: PublicInputs(now: Date(timeIntervalSince1970: 0)),
            fallbackTitle: "Host Deck",
            footer: Text("Ready"),
            prepareSelection: {},
            select: { _ in },
            openAccount: {}
        )
        #expect(panel.visibleSections == [explicit, untitled])

        let renderer = ImageRenderer(content: panel.frame(width: 291, height: 600))
        #expect(renderer.cgImage != nil)
    }

    #if os(iOS)
    @Test func stationShellAcceptsDefaultRootsAndCustomSectionedDestinationsWithFooter() {
        enum CustomDestination: String, @MainActor StationShellDestination {
            case overview, tools

            var id: String { rawValue }
            var title: String { rawValue.capitalized }
            var symbol: String { self == .overview ? "sparkles" : "wrench" }
            var rootView: some View { Text(title) }
            func sidebarFact(_ inputs: PublicInputs) -> StationShellFact? { nil }
        }

        var root: PublicRoot = .today
        let publicShell = StationShell(
            selection: Binding(get: { root }, set: { root = $0 }),
            destinations: PublicRoot.allCases
        ) { _ in }
        _ = publicShell

        var custom: CustomDestination = .overview
        let customShell = StationShell(
            selection: Binding(get: { custom }, set: { custom = $0 }),
            sections: [
                StationShellSection(id: "primary", title: "Deck", destinations: [.overview]),
                StationShellSection(id: "secondary", destinations: [.tools]),
            ],
            fallbackTitle: "Host Deck",
            onOpenAccount: { _ in }
        ) {
            Text("Status: Ready")
        }
        _ = customShell
    }

    @Test func pageShadowClipsOutTheCardInteriorAndStaysSubtleAlongTheEdge() throws {
        let margin = Int(SidebarPageShadow.margin)
        let rounded = try #require(SidebarPageShadow.render(height: 300, radius: 55)?.cgImage)
        let pixels = try rgbaPixels(of: rounded)

        #expect(pixels.alpha(atX: margin + 1, y: 150) == 0)
        #expect(pixels.alpha(atX: margin + 20, y: 150) == 0)
        #expect(pixels.alpha(atX: margin + 40, y: 30) == 0)
        #expect(pixels.alpha(atX: margin + 40, y: 270) == 0)

        let nearEdge = pixels.alpha(atX: margin - 2, y: 150)
        let overSidebarValues = pixels.alpha(atX: margin - 40, y: 150)
        #expect(nearEdge > 20)
        #expect(nearEdge < 160)
        #expect(overSidebarValues < 15)

        let square = try #require(SidebarPageShadow.render(height: 300, radius: 0)?.cgImage)
        let squarePixels = try rgbaPixels(of: square)
        #expect(squarePixels.alpha(atX: margin, y: 150) == 0)
        #expect(squarePixels.alpha(atX: margin - 2, y: 150) > 20)
    }

    private struct RGBAPixels {
        let width: Int
        let bytes: [UInt8]

        func alpha(atX x: Int, y: Int) -> UInt8 {
            bytes[(y * width + x) * 4 + 3]
        }
    }

    private func rgbaPixels(of image: CGImage) throws -> RGBAPixels {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &bytes,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return RGBAPixels(width: image.width, bytes: bytes)
    }
    #endif
}
