import CoreGraphics
import Foundation
import ImageIO
import StationCore
import SwiftUI
import Testing
@testable import StationPublicUI

struct ShareCardModelTests {
    private func agent(_ scene: PublicFixtureScene = .agents, _ id: Int = 1371) async throws -> AgentShareCard {
        let station = try await openScene(scene)
        await station.readAgents()
        let board = try #require(BuildBoard(station.inputs, agent: AgentID(id)))
        return try #require(AgentShareCard(board, in: station.inputs))
    }

    @Test func aGradedBuildPrintsItsRealNumbers() async throws {
        let card = try await agent()

        #expect(card.name == "Yixuan")
        #expect(card.grade == .init(tier: .sss, rolls: "35.7 / 47.9"))
        #expect(card.leadStats.map(\.name) == ["HP", "CRIT Rate", "CRIT DMG"])
        #expect(card.supportStats.count == AgentShareCard.supportCount)
        #expect(card.engine?.name == "Qingming Birdcage")
        #expect(card.engine?.isSignature == true)
        #expect(card.sets.map(\.pieces) == [4, 2])
        #expect(card.coreName == "F")
        #expect(card.coreUpgrades == 6)
        #expect(card.skills.map(\.name) == ["Basic", "Dodge", "Assist", "Special", "Chain", "Core"])
        #expect(card.discs.count == 6)
        #expect(card.discs.allSatisfy { $0?.grade != nil })
        #expect(card.provenance == "Enka showcase   ·   exact rolls")
        // Slot five's three flat HP rolls are two upgrades after the first.
        #expect(card.discs[4]?.lines.first { !$0.isUseful }?.upgrades == 2)
    }

    @Test func aHoYoLABOnlyBuildCarriesNoGradeAnywhere() async throws {
        let card = try await agent(.agentsHoYoLABUngraded)

        #expect(card.name == "Yixuan")
        #expect(!card.isGraded)
        #expect(card.discs.count { $0 != nil } == 6)
        #expect(card.discs.allSatisfy { $0?.grade == nil })
        #expect(card.provenance == "HoYoLAB   ·   ungraded")
    }

    @Test func anUnbuiltAgentStillMakesACard() async throws {
        let card = try await agent(.agentsUnbuilt, 1061)

        #expect(!card.isGraded)
        #expect(card.discs.count == 6)
        #expect(card.discCount == 0)
        #expect(card.sets.isEmpty)
    }

    @Test func anAssaultCycleBecomesThreeStages() async throws {
        let inputs = try await openScene(.endgameTrophyShare).inputs
        let trophy = try #require(EndgameShareCard(inputs, ref: EndgameCycleRef(.assault, 1023)))
        let card = try #require(EndgameShareCardModel(trophy, in: inputs))
        guard case .assault(let assault) = card.result else { Issue.record("expected an assault card"); return }

        #expect(card.title == "Deadly Assault")
        #expect(card.dates == "NOV 21   —   DEC 05")
        #expect(assault.score == 21_605)
        #expect(assault.stars == 9)
        #expect(assault.stages.count == 3)
        #expect(assault.stages.contains { $0.title == ["Typhon", "Destroyer"] })
        #expect(card.footer == "Deadly Assault    /    3 stages cleared")
    }

    @Test func aShiyuCycleKeepsARowForEveryFrontierItCouldNotRead() async throws {
        let inputs = try await openScene(.endgame).inputs
        let trophy = try #require(EndgameShareCard(inputs, ref: EndgameCycleRef(.shiyu, 62_031)))
        let card = try #require(EndgameShareCardModel(trophy, in: inputs))
        guard case .shiyu(let shiyu) = card.result else { Issue.record("expected a Shiyu card"); return }

        #expect(shiyu.nodes.map(\.number) == [1, 2, 3, 4, 5, 6, 7])
        #expect(shiyu.nodes.map(\.isCleared) == shiyu.nodes.map { $0.number <= shiyu.cleared })
        #expect(shiyu.nodes.contains { $0.sides.isEmpty })
    }

    @Test(arguments: [
        ("Corrupted Overlord Pompey", ["Corrupted", "Overlord Pompey"]), ("Dead End Butcher", ["Dead End", "Butcher"]),
        ("Typhon Destroyer", ["Typhon", "Destroyer"]), ("Nineveh", ["Nineveh"]),
    ])
    func bossNamesBreakWhereTheLinesAreShortest(name: String, lines: [String]) {
        #expect(EndgameShareCardModel.lines(of: name) == lines)
    }

    @Test(arguments: [("100391824", "100 391 824"), ("1000000042", "1 000 000 042"), ("42", "42"), ("", "")])
    func uidsGroupInThrees(digits: String, grouped: String) {
        #expect(ShareCardOwner.grouped(digits) == grouped)
    }

    @Test func onlyHardwareIsFree() {
        #expect(ShareCardSkin.allCases.filter { $0.access == .free } == [.hardware])
        #expect(ShareCardSkin.allCases.map(\.title) == ["Hardware", "CRT Broadcast", "Inter-Knot Press", "Titanium"])
    }

    @Test func voiceOverNeverReadsWhatThePlayerHid() {
        let hidden = ShareCardPrivacy(showsUID: false, showsServer: false, showsSlotBreakdown: true)
        let shown = ShareCardSheet.agent(ShareCardSamples.agent()).accessibilityLabel
        let kept = ShareCardSheet.agent(ShareCardSamples.agent(), privacy: hidden).accessibilityLabel

        #expect(shown == "Yixuan share card, level 60, Mindscape 0, build grade GOD, Qingming Birdcage, Belle, IK 60, America, UID 100391824")
        #expect(kept == "Yixuan share card, level 60, Mindscape 0, build grade GOD, Qingming Birdcage, Belle, IK 60")
        #expect(ShareCardSheet.endgame(ShareCardSamples.assault, privacy: hidden).accessibilityLabel
            == "Deadly Assault share card, score 68420, 9 of 9 stars, Belle, IK 60")
    }
}

/// Renders at export size, so it runs the same path a saved card takes.
@Suite(.serialized)
struct ShareCardRendererTests {
    private static let noArt: ShareCardArtwork.Loader = { _, _ in nil }
    /// A flat magenta picture, which no card draws on its own.
    private static let magenta: ShareCardArtwork.Loader = { _, _ in
        let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return context.makeImage()
    }

    private static let cards: [(sheet: (ShareCardSkin) -> ShareCardSheet, pixels: CGSize)] = [
        ({ .agent(ShareCardSamples.agent(), skin: $0, orientation: .portrait) }, CGSize(width: 2592, height: 4656)),
        ({ .agent(ShareCardSamples.agent(graded: false), skin: $0, orientation: .landscape) }, CGSize(width: 4320, height: 2430)),
        ({ .endgame(ShareCardSamples.assault, skin: $0) }, CGSize(width: 2880, height: 3840)),
        ({ .endgame(ShareCardSamples.shiyu, skin: $0) }, CGSize(width: 2880, height: 3840)),
    ]

    @Test(arguments: ShareCardSkin.allCases)
    func everyCardPrintsWholeAtThreeTimesSizeWithNoArtAtAll(skin: ShareCardSkin) async throws {
        for (make, pixels) in Self.cards {
            let data = try await ShareCardRenderer.png(make(skin), loading: Self.noArt)
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            #expect(CGImageSourceGetType(source) as String? == "public.png")
            let page = try Pixels(try #require(CGImageSourceCreateImageAtIndex(source, 0, nil)))
            #expect(CGSize(width: page.width, height: page.height) == pixels)
            // Solid from edge to edge down the middle: no strip is missing.
            #expect(stride(from: 30, to: page.height - 30, by: 30).allSatisfy { page[page.width / 2, $0].alpha == 255 })
            // Only the press sheet has square corners.
            #expect(page[0, 0].alpha == (skin == .interKnotPress ? 255 : 0))
        }
    }

    @Test func stripsJoinWithoutASeam() async throws {
        let sheet = ShareCardSheet.endgame(ShareCardSamples.assault)
        let joined = try Pixels(try await ShareCardRenderer.image(sheet, loading: Self.magenta))
        let artwork = await ShareCardArtwork.load(sheet.artworkRequests, with: Self.magenta)
        let renderer = ImageRenderer(content: ShareCardCanvas(sheet: sheet, artwork: artwork,
                                                              band: CGRect(origin: .zero, size: sheet.size))
            .frame(width: sheet.size.width, height: sheet.size.height))
        renderer.scale = ShareCardRenderer.scale
        let whole = try Pixels(try #require(renderer.cgImage))

        for band in ShareCardRenderer.bands(of: sheet.size).dropFirst() {
            let seam = Int(band.minY * ShareCardRenderer.scale)
            for y in seam - 2...seam + 1 {
                let worst = stride(from: 0, to: joined.width, by: 7).map { joined[$0, y].distance(to: whole[$0, y]) }.max() ?? 0
                #expect(worst <= 3, "row \(y) is \(worst) levels from a single pass")
            }
        }
    }

    @Test func bandsCoverTheCardOnce() {
        for size in [CGSize(width: 864, height: 1552), CGSize(width: 1440, height: 810), CGSize(width: 960, height: 1280)] {
            let bands = ShareCardRenderer.bands(of: size)
            #expect(bands.first?.minY == 0)
            #expect(bands.last?.maxY == size.height)
            #expect(zip(bands, bands.dropFirst()).allSatisfy { $0.maxY == $1.minY })
            #expect(bands.allSatisfy { $0.width * $0.height <= 48_000 })
        }
    }

    @Test func artworkLandsOnTheCard() async throws {
        let sheet = ShareCardSheet.agent(ShareCardSamples.agent(), skin: .interKnotPress, orientation: .landscape)
        let with = try Pixels(try await ShareCardRenderer.image(sheet, loading: Self.magenta))
        let without = try Pixels(try await ShareCardRenderer.image(sheet, loading: Self.noArt))
        // The first disc's middle.
        let x = (836 + 41) * 3, y = (64 + 66) * 3

        #expect(with[x, y].distance(to: .init(red: 255, green: 0, blue: 255, alpha: 255)) <= 3)
        #expect(without[x, y].distance(to: .init(red: 255, green: 0, blue: 255, alpha: 255)) > 100)
    }

    @Test func hidingDetailsTakesThemOffTheCard() async throws {
        func card(_ privacy: ShareCardPrivacy) async throws -> Pixels {
            let sheet = ShareCardSheet.agent(ShareCardSamples.agent(), orientation: .landscape, privacy: privacy)
            return try Pixels(try await ShareCardRenderer.image(sheet, loading: Self.noArt))
        }
        let open = try await card(.init())
        let uid = CGRect(x: 1150, y: 21, width: 160, height: 18), tier = CGRect(x: 1030, y: 108, width: 78, height: 50)

        let noUID = try await card(.init(showsUID: false))
        #expect(open.isPrinted(in: uid))
        #expect(!noUID.isPrinted(in: uid))
        #expect(noUID.isPrinted(in: tier))

        let noBreakdown = try await card(.init(showsSlotBreakdown: false))
        // The roll count under each tier goes; the whole build's grade stays.
        #expect(open.isPrinted(in: CGRect(x: 1040, y: 137, width: 66, height: 14)))
        #expect(!noBreakdown.isPrinted(in: CGRect(x: 1040, y: 150, width: 66, height: 14)))
        #expect(noBreakdown.isPrinted(in: CGRect(x: 70, y: 355, width: 125, height: 50)))
    }

    /// "CRIT DMG" and "48.0%" share one line in the narrowest cell.
    @Test func anUngradedDiscKeepsItsNameClearOfItsValue() async throws {
        let sheet = ShareCardSheet.agent(ShareCardSamples.agent(graded: false), orientation: .portrait)
        let page = try Pixels(try await ShareCardRenderer.image(sheet, loading: Self.noArt))

        #expect(page.isPrinted(in: CGRect(x: 104, y: 1315, width: 60, height: 20)))
        #expect(!page.isPrinted(in: CGRect(x: 180, y: 1315, width: 6, height: 20)))
        #expect(page.isPrinted(in: CGRect(x: 200, y: 1315, width: 60, height: 20)))
    }

    @Test func aCancelledExportStops() async throws {
        let task = Task { try await ShareCardRenderer.png(.endgame(ShareCardSamples.shiyu), loading: Self.noArt) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}

/// An image's pixels, for reading back what was drawn.
private struct Pixels {
    struct Pixel {
        let red, green, blue, alpha: Int

        func distance(to other: Pixel) -> Int {
            max(abs(red - other.red), abs(green - other.green), abs(blue - other.blue), abs(alpha - other.alpha))
        }

        var luma: Int { (red * 3 + green * 6 + blue) / 10 }
    }

    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init(_ image: CGImage) throws {
        (width, height) = (image.width, image.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        try #require(context).draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        self.bytes = bytes
    }

    subscript(x: Int, y: Int) -> Pixel {
        let start = (y * width + x) * 4
        return Pixel(red: Int(bytes[start]), green: Int(bytes[start + 1]), blue: Int(bytes[start + 2]), alpha: Int(bytes[start + 3]))
    }

    /// Whether type was set in `area`, in card points: bright ink on the dark casing.
    func isPrinted(in area: CGRect) -> Bool {
        let scale = ShareCardRenderer.scale
        return stride(from: Int(area.minY * scale), to: Int(area.maxY * scale), by: 1).contains { y in
            stride(from: Int(area.minX * scale), to: Int(area.maxX * scale), by: 1).contains { self[$0, y].luma > 150 }
        }
    }
}
