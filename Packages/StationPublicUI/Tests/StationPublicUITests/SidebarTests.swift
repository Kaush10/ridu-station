import CoreGraphics
import Foundation
import Observation
import StationCore
import StationDesignKit
import SwiftUI
import Synchronization
import Testing
#if os(iOS)
import UIKit
#endif
@testable import StationPublicUI

nonisolated private final class SidebarAvatarTypography: StationTypography {
    private let requestedAvatarSymbol = Mutex(false)

    var drewAvatarSymbol: Bool { requestedAvatarSymbol.withLock { $0 } }

    func font(_ spec: StationFontSpec) -> Font {
        if spec == .symbol(26) {
            requestedAvatarSymbol.withLock { $0 = true }
        }
        return SystemTypography().font(spec)
    }
}

@MainActor
struct SidebarTests {
    @Test func pageBackdropTracksTheSidebarAndRestoresAfterBackgrounding() {
        func fraction(_ progress: CGFloat, presented: Bool = true, foreground: Bool = true) -> CGFloat? {
            SidebarBlurPresentation.fraction(progress: progress, presented: presented, foreground: foreground)
        }

        #expect(fraction(1, presented: false) == nil)
        #expect(fraction(0) == nil)
        #expect(fraction(0.5) == 0.08)
        #expect(fraction(1) == 0.16)
        #expect(fraction(1.2) == 0.16)
        #expect(fraction(1, foreground: false) == nil)
        #expect(fraction(1) == 0.16)
        #expect(fraction(0.25) == 0.04)
        #expect(fraction(0, presented: false) == nil)
    }

    /// PR #38 shipped no blur. PR #40 shipped a heavy material that buried the page.
    @Test func sidebarBlurStaysInTheLightWindow() {
        #expect(SidebarBlurPresentation.maxFraction > 0.05)
        #expect(SidebarBlurPresentation.maxFraction <= 0.18)
        #expect(SidebarBlurPresentation.scrimMaxOpacity >= 0.12)
        #expect(SidebarBlurPresentation.scrimMaxOpacity <= 0.22)
        #if os(iOS)
        #expect([.systemUltraThinMaterialDark, .dark].contains(SidebarBlurPresentation.style))
        #endif
    }

    @Test func accountHeaderUsesTheLinkedProfilesHoYoLABAvatar() async throws {
        var inputs = try await openScene(.today).inputs
        let role = try #require(inputs.account.role)
        inputs.remoteArt = true
        let avatar = try #require(StationShellAccountHeader(inputs: inputs, openAccount: {}).avatarURL)
        #expect(avatar.absoluteString == "https://enka.network/ui/zzz/IconRoleCircle13.png")

        inputs.account = .uidOnly(role)
        #expect(StationShellAccountHeader(inputs: inputs, openAccount: {}).avatarURL == nil)

        inputs.account = .none
        #expect(StationShellAccountHeader(inputs: inputs, openAccount: {}).avatarURL == nil)
    }

    @Test(arguments: [nil, URL(string: "https://uncached-avatar.invalid/profile.png")] as [URL?])
    func accountHeaderDrawsFallbackWithoutLoadedAvatar(avatar: URL?) {
        let now = Date(timeIntervalSince1970: 0)
        var inputs = PublicInputs(now: now, account: .hoyolab(fixtureRole, fixtureAccount))
        let stats = HoYoLABAccountStats(activeDays: 1, agentsOwned: 1, bangboosOwned: 0, achievements: 0,
                                        shiyuFrontiers: 0, reputation: "", avatarURL: avatar)
        inputs.archive.roster.recordStats(stats, for: fixtureRole.uid, readAt: now)

        let typography = SidebarAvatarTypography()
        let header = StationShellAccountHeader(inputs: inputs, openAccount: {})
        ImageRenderer(content: header.environment(\.stationTypography, typography).frame(width: 290))
            .render { _, _ in }

        #expect(typography.drewAvatarSymbol)
    }

    @Test func sidebarDefaultsToAllSixRootsWithNoFactOnCodex() {
        let roots = PublicRoot.allCases
        #expect(roots.count == 6)
        #expect(roots.map(\.rawValue) == ["today", "agents", "codex", "events", "pulls", "endgame"])
        #expect(roots.map(\.title) == ["Today", "Agents", "Codex", "Events", "Pulls", "Endgame"])
        #expect(PublicRoot.codex.symbol == "book.closed")
        let inputs = PublicInputs(now: Date(timeIntervalSince1970: 0))
        #expect(PublicRoot.codex.sidebarFact(inputs) == nil)
    }

    @Test func sidebarRestoresOrderAndPinsAndKeepsHiddenRowsInPlace() {
        let ids = ["today", "events", "agents"]
        var layout = SidebarLayout(ids: ids)
        layout.toggle("events")
        layout.move(from: IndexSet(integer: 2), to: 0)
        var restored = SidebarLayout(ids: ids, saved: layout.data)
        #expect(restored.order == ["agents", "today", "events"])
        #expect(restored.hidden == ["events"])
        restored.toggle("today")
        #expect(!restored.canToggle("agents"))
        restored.toggle("agents")
        #expect(restored.hidden == ["today", "events"])
        restored.toggle("events")
        #expect(restored.hidden == ["today"])
        #expect(restored.order == layout.order)
    }

    @Test func sidebarReconcilesChangedDestinationsAndUnreadablePreferences() {
        var layout = SidebarLayout(ids: ["today", "events", "agents"])
        layout.toggle("events")
        layout.move(from: IndexSet(integer: 2), to: 0)
        let ids = ["today", "agents", "codex"]
        let updated = SidebarLayout(ids: ids, saved: layout.data)
        #expect(updated.order == ["agents", "today", "codex"])
        #expect(updated.hidden.isEmpty)
        #expect(SidebarLayout(ids: ["events"], saved: layout.data).hidden.isEmpty)
        #expect(SidebarLayout(ids: ids, saved: Data([0xff])) == SidebarLayout(ids: ids))
    }

    @Test(arguments: [(375.0, 278.0), (393.0, 291.0), (402.0, 298.0), (440.0, 304.0), (768.0, 304.0)])
    func compactWidth(screen: CGFloat, width: CGFloat) {
        #expect(SidebarMotion.width(for: screen) == width)
    }

    @Test func closedSidebarClaimsOnlyRightwardEdgePans() throws {
        let swipe = try #require(SidebarSwipe(isOpen: false, canOpenFromEdge: true, startX: 28))
        #expect(swipe.accepts(CGPoint(x: 10, y: -4)))
        #expect(!swipe.accepts(.zero))
        #expect(!swipe.accepts(CGPoint(x: -10, y: 0)))
        #expect(!swipe.accepts(CGPoint(x: 5, y: -12)))
        #expect(!swipe.accepts(CGPoint(x: 10, y: 10)))
        #expect(SidebarSwipe(isOpen: false, canOpenFromEdge: true, startX: 29) == nil)
        #expect(SidebarSwipe(isOpen: false, canOpenFromEdge: false, startX: 4) == nil)
    }

    @Test func openSidebarCanDragFromAnywhereAndStillScrollVertically() throws {
        let swipe = try #require(SidebarSwipe(isOpen: true, canOpenFromEdge: false, startX: 350))
        #expect(swipe.accepts(CGPoint(x: -12, y: 1)))
        #expect(swipe.accepts(CGPoint(x: 12, y: 1)))
        #expect(!swipe.accepts(CGPoint(x: -4, y: 10)))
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
        let drag = SidebarDrag(wasOpen: wasOpen, width: 300)
        let direction: CGFloat = wasOpen ? -1 : 1
        let crossings = [104, 105, 104, 107, 91, 106, 90, 106].map {
            drag.crossesCommitPoint(translation: direction * CGFloat($0))
        }
        #expect(crossings == [false, true, false, false, false, false, false, true])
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

    /// Green is the lit cell of the Agents build grades. The other states keep their own colors.
    @Test(arguments: [
        (SidebarBattery.State.green, 0x8DFF9E), (.amber, 0xFFD27A), (.cobalt, 0x9DB8FF), (.crimson, 0xFF9AA2),
    ] as [(SidebarBattery.State, Int)])
    func batteryBarsAndIconShareTheStateColor(state: SidebarBattery.State, hex: Int) throws {
        let reading = SidebarBattery(state: state, current: 240, maximum: 240, timing: .text(""))
        let renderer = ImageRenderer(content: SidebarBatteryView(battery: reading).frame(width: 252))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let sRGB = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: sRGB,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        func matches(_ x: Int, _ y: Int) -> Bool {
            let offset = y * context.bytesPerRow + x * 4
            return [16, 8, 0].enumerated().allSatisfy { channel, shift in
                abs(Int(pixels[offset + channel]) - (hex >> shift & 0xFF)) <= 2
            }
        }
        // Four 60-point bars with 4-point gaps, then the 16-point icon under them.
        for x in [60, 188, 316, 444] { #expect(matches(x, 4)) }
        let iconPixels = (22..<image.height).reduce(0) { total, y in total + (0..<32).count { matches($0, y) } }
        #expect(iconPixels > 40)
    }

    @Test func theFirstFullReadingShowsNoInventedElapsedTimeOrOverflow() {
        let now = Date(timeIntervalSince1970: 0)
        let reading = BatteryReading(current: 240, max: 240, fullAt: now, provenance: .live(readAt: now))
        let footer = SidebarBattery(reading, now: now)
        #expect(footer.state == .cobalt)
        #expect(footer.estimate == nil)
        #expect(footer.timing == .full(nil))
    }

    @Test func hostBatteryPresentationSupportsDirectAndRawReadings() {
        let locale = Locale(identifier: "en_US")
        let now = Date(timeIntervalSince1970: 0)

        let direct = SidebarBattery(
            state: .amber,
            current: 210,
            maximum: 240,
            timing: .text("Full in 3h")
        )
        #expect(direct.chambers == [1, 1, 1, 0.5])
        #expect(direct.countDetail == " / 240")
        #expect(direct.timing.text(locale: locale, timeZone: .gmt) == "Full in 3h")
        #expect(ImageRenderer(content: SidebarBatteryView(battery: direct).frame(width: 240)).cgImage != nil)

        let rawNearCap = SidebarBattery(
            current: 195,
            maximum: 240,
            fullAt: now.addingTimeInterval(10_800),
            now: now
        )
        #expect(rawNearCap.state == .amber)
        #expect(rawNearCap.timing == .countdown(10_800))

        let rawNoEta = SidebarBattery(current: 150, maximum: 240, fullAt: nil, now: now)
        #expect(rawNoEta.state == .green)
        #expect(rawNoEta.timing == .text(""))
        #expect(ImageRenderer(content: SidebarBatteryView(battery: rawNoEta).frame(width: 240)).cgImage != nil)

        let rawCapped = SidebarBattery(
            current: 240,
            maximum: 240,
            fullAt: nil,
            observedFullAt: now.addingTimeInterval(-50 * 3600),
            backupEstimate: 166,
            now: now
        )
        #expect(rawCapped.state == .crimson)
        #expect(rawCapped.estimateDetail == "+166 est.")
        #expect(rawCapped.timing.text(locale: locale, timeZone: .gmt) == "Full 50h")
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

        var selected: HostDestination = .console
        let inputs = PublicInputs(now: Date(timeIntervalSince1970: 0))
        let list = StationShellDestinationList(
            selection: Binding(get: { selected }, set: { selected = $0 }),
            sections: [empty, explicit, untitled],
            inputs: inputs
        )
        #expect(list.visibleSections == [explicit, untitled])

        let panel = SidebarPanel(
            sidebarIdentifier: "sidebar",
            header: StationShellAccountHeader(fallbackTitle: "Host Deck", inputs: inputs, openAccount: {}),
            rows: list,
            footer: StationShellBatteryFooter(inputs: inputs) {
                Text("Ready")
            }
        )

        let renderer = ImageRenderer(content: panel.frame(width: 291, height: 600))
        #expect(renderer.cgImage != nil)
    }

    #if os(iOS)
    @Test(arguments: [SidebarBattery.State.green, .amber, .cobalt, .crimson])
    func batteryFillIsSolidAndEmptyChambersStayRecessed(state: SidebarBattery.State) throws {
        let reading = SidebarBattery(state: state, current: 90, maximum: 240, timing: .text(""))
        let renderer = ImageRenderer(content: SidebarBatteryView(battery: reading).frame(width: 252))
        renderer.scale = 2
        let pixels = try rgbaPixels(of: #require(renderer.cgImage))
        // Four 60-point chambers with 4-point gaps. Sample the full, half-full and empty interiors.
        let fill = pixels.luminance(atX: 10, y: 3)
        #expect(fill > 100)
        for x in [60, 110, 138, 178] {
            #expect(abs(pixels.luminance(atX: x, y: 3) - fill) < 2)
        }
        #expect(pixels.luminance(atX: 210, y: 3) < 25)
        #expect(pixels.luminance(atX: 300, y: 1) < pixels.luminance(atX: 300, y: 6))
    }

    @Test(arguments: [true, false])
    func selectionReplacesThePageBeforeTheSidebarStartsClosing(reduced: Bool) {
        let motion = SidebarMotionModel(isOpen: true)
        motion.layout(width: 300, reduceMotion: reduced, externalIsOpen: nil)
        var root = PublicRoot.today
        motion.actions.select {
            #expect(motion.position(for: 300) == 300)
            root = .codex
        }
        #expect(root == .codex)
        #expect(motion.position(for: 300) == 0)
        motion.actions.select { root = .events }
        #expect(root == .codex)
    }

    @Test(arguments: [true, false], [true, false])
    func reversingTheExternalBindingDuringSettleKeepsTheLatestRequest(open: Bool, reduced: Bool) async throws {
        var requested = open
        var writes: [Bool] = []
        let motion = SidebarMotionModel(isOpen: open)
        let binding = Binding(get: { requested }, set: { writes.append($0); requested = $0 })
        motion.layout(width: 300, reduceMotion: reduced, externalIsOpen: binding)
        requested.toggle()
        motion.externalOpenChanged(requested)
        requested.toggle()
        motion.externalOpenChanged(requested)
        for _ in 0..<200 where motion.isSettling { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!motion.isSettling)
        #expect(motion.isOpen == open)
        #expect(motion.coversPage == open)
        #expect(writes.isEmpty)
    }

    @Test func draggingKeepsShellActionsStableAndOnlyInvalidatesMotionReaders() {
        let motion = SidebarMotionModel(isOpen: false)
        motion.layout(width: 300, reduceMotion: false, externalIsOpen: nil)
        let actions = motion.actions
        #expect(!actions.isPresentingSidebar)

        motion.updateDrag(translation: 15)
        #expect(actions.isPresentingSidebar)
        #expect(!actions.isOpen)
        #expect(motion.position(for: 300) == 15)

        let shellChanged = Mutex(false)
        let transformChanged = Mutex(false)
        withObservationTracking {
            _ = actions.isPresentingSidebar
            _ = actions.isOpen
            _ = motion.canInteractWithSidebar
        } onChange: {
            shellChanged.withLock { $0 = true }
        }
        withObservationTracking {
            _ = motion.position(for: 300)
        } onChange: {
            transformChanged.withLock { $0 = true }
        }

        motion.updateDrag(translation: 80)
        #expect(motion.actions === actions)
        #expect(motion.position(for: 300) == 80)
        #expect(!shellChanged.withLock { $0 })
        #expect(transformChanged.withLock { $0 })
    }

    @Test func stationShellAcceptsDefaultRootsCustomSectionsAndCallerOwnedPages() {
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

        var menuOpen = false
        var presenting = false
        let hostShell = StationShell(
            isOpen: Binding(get: { menuOpen }, set: { menuOpen = $0 }),
            canOpenFromEdge: true,
            pageBackground: .black,
            sidebarIdentifier: "host.sidebar",
            closeIdentifier: "host.sidebar.close",
            onPresentingChange: { presenting = $0 }
        ) { shell in
            VStack {
                StationShellMenuButton(accessibilityIdentifier: "host.sidebar.open")
                Text(shell.isPresentingSidebar ? "Hidden" : "Visible")
            }
        } header: { shell in
            Button("Settings") {
                shell.closeAndPerform {}
            }
        } rows: { _ in
            VStack(spacing: 2) {
                StationShellSectionHeader("Tools")
                StationShellRow(
                    title: "Overview",
                    symbol: "sparkles",
                    fact: StationShellFact(value: "Live", tone: .quiet),
                    isSelected: true,
                    accessibilityIdentifier: "host.sidebar.overview"
                ) {}
            }
        } footer: { shell in
            VStack(spacing: 8) {
                SidebarBatteryView(battery: SidebarBattery(state: .green, current: 180, maximum: 240, timing: .text("Full 3:30 PM")))
                Button("Status") {
                    shell.closeAndPerform {}
                }
            }
        }
        _ = hostShell
        #expect(!presenting)

        let noFooterHostShell = StationShell(
            isOpen: Binding(get: { menuOpen }, set: { menuOpen = $0 }),
            canOpenFromEdge: false
        ) { _ in
            Text("Page")
        } header: { _ in
            Text("Header")
        } rows: { _ in
            Text("Rows")
        }
        _ = noFooterHostShell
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

    @Test func openSidebarSoftensThePageWithoutBuryingIt() async throws {
        let closed = try await renderedSidebarPage(isOpen: false)
        let open = try await renderedSidebarPage(isOpen: true)

        // The closed page proves the renderer drew the pattern, so the open measurements mean something.
        #expect(closed.edgeStep > 0.9)
        #expect(closed.cardContrast > 180)
        #expect(closed.stripeDepth > 0.9)

        #expect(open.edgeStep < 0.25, "No blur: card edges are still sharp")
        #expect(open.stripeDepth > 0.35, "Blur too wide: 10pt bars have merged")
        #expect(open.cardContrast > 0.65 * closed.cardContrast, "Page too dark or tinted: cards sink into the ground")
    }

    @Test func pageBlurStaysOnThePageWhileTheSidebarCloses() async throws {
        let probe = HitProbeBox()
        var isOpen = true
        var actions: StationShellActions?
        let shell = StationShell(isOpen: Binding(get: { isOpen }, set: { isOpen = $0 })) { shell in
            let _ = (actions = shell)
            HitProbeRepresentable(box: probe)
        } header: { _ in
            Color.clear.frame(height: 48)
        } rows: { _ in
            Color.clear.frame(height: 44)
        }
        .environment(\.scenePhase, .active)

        let window = makeHostedWindow(rootView: shell, size: CGSize(width: 402, height: 874))
        defer { window.isHidden = true }
        try await settleHosting(window)

        func blur(in view: UIView) -> UIVisualEffectView? {
            (view as? UIVisualEffectView) ?? view.subviews.lazy.compactMap { blur(in: $0) }.first
        }
        let page = try #require(probe.view), sidebar = try #require(actions)
        sidebar.close()
        var travel: [(page: CGFloat, blur: CGFloat?)] = []
        for _ in 0..<200 where sidebar.isPresentingSidebar {
            travel.append((page.convert(CGPoint.zero, to: window).x, blur(in: window)?.convert(CGPoint.zero, to: window).x))
            try await Task.sleep(for: .milliseconds(5))
        }
        let sliding = travel.filter { $0.page > 1 && $0.page < 297 }
        #expect(sliding.count > 5)
        for frame in sliding {
            let blur = try #require(frame.blur, "The page lost its blur at \(frame.page)")
            #expect(abs(blur - frame.page) < 1)
        }
    }

    @Test func aHeadThatArrivesUnderTheSidebarBuildsItsExpandedInstrumentOnceTheSidebarCloses() async throws {
        var built = 0, removed = 0
        var isOpen = true
        var actions: StationShellActions?
        let shell = StationShell(isOpen: Binding(get: { isOpen }, set: { isOpen = $0 })) { shell in
            let _ = (actions = shell)
            NavigationStack {
                PublicHead(detent: .constant(.compact), lip: .unlit, readout: "", title: "") {
                    EmptyView()
                } medium: {
                    Color.clear.frame(height: 200)
                } expanded: {
                    Color.clear.frame(height: 400).onAppear { built += 1 }.onDisappear { removed += 1 }
                } content: {
                    EmptyView()
                }
            }
        } header: { _ in
            Color.clear.frame(height: 48)
        } rows: { _ in
            Color.clear.frame(height: 44)
        }

        let window = makeHostedWindow(rootView: shell, size: CGSize(width: 402, height: 874))
        defer { window.isHidden = true }
        try await settleHosting(window)
        let sidebar = try #require(actions)
        #expect(built == 0)

        sidebar.close()
        for _ in 0..<200 where built == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(built == 1)
        #expect(!sidebar.isPresentingSidebar)

        sidebar.open()
        for _ in 0..<200 where !sidebar.isOpen { try await Task.sleep(for: .milliseconds(10)) }
        try await settleHosting(window)
        #expect(sidebar.isOpen)
        #expect(built == 1 && removed == 0)
    }

    @Test func openStationShellShadowDoesNotInterceptRightHalfSidebarTouches() async throws {
        let headerProbe = HitProbeBox()
        let rowProbe = HitProbeBox()
        var isOpen = true

        let shell = StationShell(
            isOpen: Binding(get: { isOpen }, set: { isOpen = $0 }),
            sidebarIdentifier: "test.sidebar",
            closeIdentifier: "test.sidebar.close"
        ) { _ in
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } header: { _ in
            HitProbeRepresentable(box: headerProbe)
                .frame(maxWidth: .infinity, minHeight: 48, maxHeight: 48)
        } rows: { _ in
            HitProbeRepresentable(box: rowProbe)
                .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
        } footer: { _ in
            Color.clear.frame(height: 24)
        }

        let window = makeHostedWindow(rootView: shell, size: CGSize(width: 402, height: 874))
        defer { window.isHidden = true }

        // Let `.task(id: ScreenEdge(...))` render `SidebarPageShadow`, commit `shadow`, and finish layout.
        try await settleHosting(window)

        let headerView = try #require(headerProbe.view)
        let rowView = try #require(rowProbe.view)
        let headerRect = headerView.convert(headerView.bounds, to: window)
        let rowRect = rowView.convert(rowView.bounds, to: window)

        #expect(headerRect.minX <= 60)
        #expect(headerRect.maxX >= 252)
        #expect(rowRect.minX <= 60)
        #expect(rowRect.maxX >= 252)

        // Control check: left half (outside the shadow's 138..298 overlap) reaches the sidebar probes.
        #expect(window.hitTest(CGPoint(x: 60, y: headerRect.midY), with: nil) === headerView)
        #expect(window.hitTest(CGPoint(x: 60, y: rowRect.midY), with: nil) === rowView)

        for x in [CGFloat(240), CGFloat(246), CGFloat(252)] {
            let headerPoint = CGPoint(x: x, y: headerRect.midY)
            let headerHit = window.hitTest(headerPoint, with: nil)
            #expect(
                headerHit === headerView,
                "Expected hitTest at \(headerPoint) to reach sidebar header view, got \(String(describing: headerHit))"
            )

            let rowPoint = CGPoint(x: x, y: rowRect.midY)
            let rowHit = window.hitTest(rowPoint, with: nil)
            #expect(
                rowHit === rowView,
                "Expected hitTest at \(rowPoint) to reach sidebar row view, got \(String(describing: rowHit))"
            )
        }
    }

    @Test func sidebarPanelContainsChildrenSoOuterIdentifierDoesNotClobberHeaderOrFooter() {
        let sidebarPanel = SidebarPanel(
            sidebarIdentifier: "zzz.sidebar",
            header: Button("Account") {}
                .accessibilityIdentifier("zzz.sidebar.account"),
            rows: Button("Today") {}
                .accessibilityIdentifier("zzz.sidebar.today"),
            footer: Button("PC") {}
                .accessibilityIdentifier("zzz.sidebar.pc")
        )

        let outerModifiers = outerAccessibilityModifiers(of: sidebarPanel.body)
        let modifierDescriptions = outerModifiers.map { String(describing: $0) }
        #expect(!outerModifiers.isEmpty, "Expected SidebarPanel body to attach outer accessibility modifiers")

        let attachmentIndex = outerModifiers.firstIndex {
            String(describing: type(of: $0)).contains("AccessibilityAttachmentModifier")
        }
        let containIndex = outerModifiers.firstIndex { modifier in
            let behavior = Mirror(reflecting: modifier).children.first { $0.label == "behavior" }?.value
            return behavior.map { String(describing: $0).localizedCaseInsensitiveContains("contain") } ?? false
        }
        #expect(
            containIndex != nil,
            "Expected SidebarPanel outer VStack to apply .accessibilityElement(children: .contain); got \(modifierDescriptions)"
        )
        if let attachmentIndex, let containIndex {
            #expect(
                containIndex > attachmentIndex,
                "Expected .accessibilityElement(children: .contain) before .accessibilityIdentifier; got \(modifierDescriptions)"
            )
        }
    }

    private func outerAccessibilityModifiers(of view: Any) -> [Any] {
        var modifiers: [Any] = []
        var current: Any? = view
        while let node = current {
            let mirror = Mirror(reflecting: node)
            let content = mirror.children.first { $0.label == "content" }?.value
            let modifier = mirror.children.first { $0.label == "modifier" }?.value
            guard let content, let modifier else { break }
            if String(describing: type(of: modifier)).contains("Accessibility") {
                modifiers.append(modifier)
            }
            current = content
        }
        return modifiers
    }

    private final class HitProbeBox {
        weak var view: UIView?
    }

    private struct HitProbeRepresentable: UIViewRepresentable {
        let box: HitProbeBox

        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.isUserInteractionEnabled = true
            box.view = view
            return view
        }

        func updateUIView(_ uiView: UIView, context: Context) {
            box.view = uiView
        }
    }

    /// A bright card over 10pt bars on charcoal, the two scales of detail a real page has.
    private struct SidebarBlurPattern: View {
        var body: some View {
            ZStack(alignment: .topLeading) {
                Color(white: 0.09)
                Color(white: 0.86).frame(width: 90, height: 70).offset(x: 40, y: 20)
                ForEach(0..<7, id: \.self) { index in
                    Color(white: 0.86).frame(width: 10, height: 70).offset(x: 40 + CGFloat(index) * 20, y: 120)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private struct SidebarPageSample {
        /// Luminance difference between the middle of the card and bare ground.
        let cardContrast: Double
        /// Largest one-pixel jump across the card's edge, as a share of `cardContrast`. 1 is razor sharp.
        let edgeStep: Double
        /// Peak-to-trough depth of the bars, as a share of `cardContrast`. 0 is a flat smear.
        let stripeDepth: Double
    }

    private func renderedSidebarPage(isOpen: Bool) async throws -> SidebarPageSample {
        let travel = 20
        let size = CGSize(width: 260, height: 220)
        let page = SidebarBlurPattern()
            .modifier(SidebarPageMotion(motion: SidebarMotionModel(isOpen: isOpen), width: CGFloat(travel),
                                        height: size.height, radius: 0, top: 0, bottom: 0, presentsSidebar: isOpen))
            .ignoresSafeArea()
            // Package tests have no window scene, so the phase would otherwise read as backgrounded.
            .environment(\.scenePhase, .active)

        let window = makeHostedWindow(rootView: page, size: size)
        defer { window.isHidden = true }
        window.overrideUserInterfaceStyle = .dark
        try await settleHosting(window)

        let pixels = try rgbaPixels(of: renderedFrame(of: window))
        let shift = isOpen ? travel : 0
        func luminance(_ x: Int, _ y: Int) -> Double { pixels.luminance(atX: x + shift, y: y) }

        let contrast = luminance(85, 55) - luminance(170, 55)
        let step = (20..<62).map { abs(luminance($0 + 1, 55) - luminance($0, 55)) }.max() ?? 0
        let bars = (80..<120).map { luminance($0, 155) }
        let depth = (bars.max() ?? 0) - (bars.min() ?? 0)
        return SidebarPageSample(cardContrast: contrast, edgeStep: step / max(contrast, 1),
                                 stripeDepth: depth / max(contrast, 1))
    }
    #endif
}
