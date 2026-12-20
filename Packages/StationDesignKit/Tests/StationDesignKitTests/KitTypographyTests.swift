import CoreText
import Foundation
import SwiftUI
import Synchronization
import Testing
@testable import StationDesignKit

nonisolated final class RecordingTypography: StationTypography {
    private let asked = Mutex<[StationFontSpec]>([])

    var specs: Set<StationFontSpec> { asked.withLock { Set($0) } }

    func font(_ spec: StationFontSpec) -> Font {
        asked.withLock { $0.append(spec) }
        return .custom("Courier", size: spec.size)
    }
}

struct KitTypographyTests {
    private func render(_ view: some View) -> Set<StationFontSpec> {
        let typography = RecordingTypography()
        let renderer = ImageRenderer(content: view.environment(\.stationTypography, typography).frame(width: 390))
        #expect(renderer.cgImage != nil)
        return typography.specs
    }

    /// Paper sets the Pulls Table's figures at wdth 112 and 120, between SF Pro's named widths, which `Font.width`
    /// snaps to.
    @Test func aWidthBetweenTheNamedOnesSetsBetweenThem() {
        func points(_ style: PublicTextStyle) -> Int {
            let renderer = ImageRenderer(content: Text("70.7%").publicText(style).fixedSize())
            renderer.scale = 1
            return renderer.cgImage?.width ?? 0
        }
        let standard = points(PublicTextStyle(15, .semibold, tabular: true))
        let paper = points(PublicTextStyle(15, .semibold, axes: .init(width: 112, weight: 650), tabular: true))
        let expanded = points(PublicTextStyle(15, .semibold, expanded: true, tabular: true))
        #expect(standard > 0)
        #expect(standard < paper)
        #expect(paper < expanded)
        #expect(render(Text("70.7%").publicText(PublicTextStyle(15, .semibold, axes: .init(width: 112, weight: 650), tabular: true)))
                == [.text(15, .semibold, axes: .init(width: 112, weight: 650), tabular: true)])
    }

    @Test func textAsksTheInjectedTypography() {
        #expect(render(Text("Notorious Hunt").publicText(PublicType.rowTitle)) == [.text(15, .semibold)])
        #expect(render(Text("Station").publicText(PublicType.displayName)) == [.text(40, .black)])
    }

    @Test func figuresAskForTheirDigitsAndUnit() {
        let figure = PublicFigure("182", unit: " of 240", style: PublicType.figureHero)

        #expect(render(figure) == [.text(44, .bold, expanded: true, tabular: true), .text(13)])
    }

    @Test func theLCDAsksForItsMonospacedFace() {
        #expect(render(PublicLCD(text: "BAT 182/240")) == [.lcd(12, .medium)])
    }

    @Test func canvasLabelsAskTheInjectedTypography() {
        let day = ActivityDay(id: "2026-12-04", level: .unobserved)
        let month = ActivityMonth(name: "Dec", columns: [[day, day, day, day, day, day, day]])

        #expect(render(ActivityGrid(months: [month])) == [.text(9, .semibold)])
        #expect(render(ActivityGrid(months: [month], style: .calendar)) == [.text(9, .semibold), .text(11, .bold)])
    }

    @Test func dynamicTypeReachesTheTypographyCappedAtTheStyle() {
        let typography = RecordingTypography()
        _ = typography.font(PublicType.rowTitle, scale: 1.5)
        _ = typography.font(PublicType.figureRow, scale: 2)

        #expect(typography.specs == [.text(22.5, .semibold), .text(26, .bold, expanded: true, tabular: true)])
    }

    @Test func theDefaultResolvesSystemTextAndExpandedDigits() {
        let environment = EnvironmentValues()
        let system = environment.stationTypography
        let context = environment.fontResolutionContext
        let text = system.font(.text(15, .semibold)).resolve(in: context)
        let digits = system.font(.text(44, .bold, expanded: true, tabular: true)).resolve(in: context)
        let systemText = Font.system(size: 15, weight: .semibold).resolve(in: context)

        #expect(system is SystemTypography)
        #expect(CTFontCopyPostScriptName(text.ctFont) == CTFontCopyPostScriptName(systemText.ctFont))
        #expect(CTFontCopyFamilyName(digits.ctFont) == CTFontCopyFamilyName(systemText.ctFont))
        #expect(digits.width == .expanded)
        #expect(system.font(.text(44, .bold, expanded: true, tabular: true))
            == Font.system(size: 44, weight: .bold).width(.expanded).monospacedDigit())
        #expect(system.font(.text(40, .black, italic: true)) == Font.system(size: 40, weight: .black).italic())
        #expect(system.font(.lcd(12, .medium)) == Font.system(size: 12, weight: .medium, design: .monospaced))
        #expect(system.font(.symbol(18, .medium)) == Font.system(size: 18, weight: .medium))
    }

    @Test func everyFontGoesThroughTheTypography() throws {
        let sources = PublicBoundaryTests.packageRoot.appending(path: "Sources/StationDesignKit")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "StationTypography.swift" }
        let direct = try files.flatMap { url in
            try String(contentsOf: url, encoding: .utf8).split(separator: "\n").enumerated()
                .filter { $0.element.contains(/Font\.(system|custom)\(|\.font\(\.(system|custom)\(|\.system\(size:|UIFont|NSFont/) }
                .map { "\(url.lastPathComponent):\($0.offset + 1)" }
        }
        #expect(direct.isEmpty, "\(direct.joined(separator: "\n"))")
    }
}

@MainActor
struct PublicLCDTextTests {
    @Test func theStarIsDrawnAndEveryOtherCharacterStaysText() {
        let runs = PublicLCDText.runs("★6 · 14,920").map { "\($0.isStar ? "*" : "")\($0.text)" }
        #expect(runs == ["*★", "6 · 14,920"])
        #expect(PublicLCDText.runs("★ 1/3").map(\.isStar) == [true, false])
        #expect(PublicLCDText.runs("36").map(\.isStar) == [false])
    }

    @Test func theStarFillsItsBoxPointUp() {
        let bounds = PublicStar().path(in: CGRect(x: 0, y: 0, width: 9.2, height: 9.1)).boundingRect
        #expect(abs(bounds.minX) < 0.001 && abs(bounds.maxX - 9.2) < 0.001)
        #expect(abs(bounds.minY) < 0.001 && abs(bounds.maxY - 9.1) < 0.001)
    }
}
