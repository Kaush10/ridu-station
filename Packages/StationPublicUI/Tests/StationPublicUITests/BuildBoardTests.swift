import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct BuildBoardTests {
    private func build(_ agent: Int, in scene: PublicFixtureScene = .agents) async throws -> BuildBoard {
        let station = try await openScene(scene)
        await station.readAgents()
        return try #require(BuildBoard(station.inputs, agent: AgentID(agent)))
    }

    @Test func yixuanGradesSSSFromEnkaExactRolls() async throws {
        let board = try await build(1371)
        let report = try #require(board.report)

        #expect(report.tier == .sss)
        #expect(report.precision == .exactEnka)
        #expect(report.ceilingLabel == "35.7 / 47.9 eff. rolls · Rupture ceiling")
        #expect(board.sets.map(\.name) == ["Yunkui Tales", "Branch & Blade Song"])
        #expect(board.sets.map(\.bonus) == ["4-piece on", "CRIT DMG +16%"])
        #expect(board.engine?.refinement == 2)
        #expect(board.engine?.isSignature == true)
        #expect(board.sinceBaseline.map { BuildFormat.delta($0.delta) } == "+3.3")
        let weakest = try #require(board.weakest)
        #expect(weakest.slot == .five)
        #expect(weakest.main == .etherDMG)
        #expect(weakest.wasted?.stat == .flatHP)
        #expect(weakest.wasted?.rolls == 3)
        #expect(BuildFormat.rolls(weakest.effectiveRolls) == "4.7")
        #expect(BuildFormat.rolls(weakest.headroom) == "3.5")
        #expect(board.agent.build?.value.skills[.core].map(BuildFormat.core) == "F")
        #expect(ShareWords.detail(board) == "60 · M0 · Qingming Birdcage · Refinement 2")
    }

    @Test func unchangedBuildDoesNotAdvertiseARollGain() async throws {
        let claret = try await build(1611)
        #expect(claret.sinceBaseline?.delta == 0)
        #expect(claret.visibleChange == nil)
        #expect(claret.readout(.overview).accent == nil)
    }

    @Test func corinHasNoDiscsSoTheKitStandsIn() async throws {
        let board = try await build(1061, in: .agentsUnbuilt)
        #expect(board.state == .unbuilt(discs: 0))
        #expect(board.suggested?.fourPiece != nil)
    }

    @Test func threeDiscsReadAsPartialWithTwoMoreForTheFourPiece() async throws {
        let board = try await build(1371, in: .agentsPartial)
        #expect(board.state == .unbuilt(discs: 3))
        #expect(board.sets.map(\.bonus) == ["HP +10%", "1 of 2 on"])
        #expect(board.fourPieceShort?.name == "Yunkui Tales")
        #expect(board.fourPieceShort?.needs == 2)
    }

    @Test func anOffStepLineLeavesTheBuildUngraded() async throws {
        let board = try await build(1371, in: .agentsHoYoLABUngraded)
        #expect(board.state == .ungraded(offStep: 1))
        #expect(board.slots.filter(\.isOffStep).map(\.slot) == [.four])
    }

    @Test func yixuanShowsCoreStatsKitRowAndPerDiscTiers() async throws {
        let board = try await build(1371)
        let report = try #require(board.report)

        #expect(board.coreStats == [.hp, .critRate, .critDMG])
        #expect(board.dock == nil)
        #expect(report.kitFloorApplied == false)
        let hp = try #require(report.kitTargets.first)
        let figure = BuildOverviewWords.kitFigure(hp)
        #expect(figure.figure == "18,865")
        #expect(figure.unit == " / 18,000 HP")
        #expect(BuildOverviewWords.kitStatus(hp) == "Met")
        #expect(hp.reason == "Endgame HP-to-Sheer Force target")
        #expect(BuildOverviewWords.kitTally(report.kitTargets) == "1 of 1 met")
        #expect(report.slots.map(\.tier) == [.god, .ss, .god, .sss, .s, .god])
        #expect(BuildFormat.discRolls(try #require(board.slot(.one)?.grade)) == "6.7/8.2")
    }

    @Test func claretKitTargetsStayShortWithTheGapNamed() async throws {
        let board = try await build(1611)
        let targets = try #require(board.report).kitTargets

        #expect(targets.map { BuildOverviewWords.kitStatus($0) } == ["160 short", "38.2% short"])
        #expect(targets.map { BuildOverviewWords.kitFigure($0).figure } == ["2,340", "89.8%"])
        #expect(targets.map { BuildOverviewWords.kitFigure($0).unit } == [" / 2,500 DEF", " / 128.0% CRIT Rate"])
        #expect(BuildOverviewWords.kitTally(targets) == "0 of 2 met")
    }

    @Test func velinaWearsAZeroDiscAndKeepsEnergyRegenToTwoDecimals() async throws {
        let board = try await build(1561)
        let report = try #require(board.report)

        #expect(report.slots[1].tier == .zero)
        #expect(BuildFormat.discRolls(report.slots[1]) == "6.4/7.1")
        let regen = try #require(report.kitTargets.first { $0.stat == .energyRegen })
        #expect(BuildFormat.value(regen.current, stat: .energyRegen) == "2.88")
        #expect(BuildOverviewWords.kitFigure(regen).figure == "2.88")
    }

    @Test func nicoleEnergyRegenReadsOneDecimalAndTheFloorStaysA() async throws {
        let board = try await build(1031)
        let report = try #require(board.report)
        let regen = try #require(report.kitTargets.first { $0.stat == .energyRegen })

        let figure = BuildOverviewWords.kitFigure(regen)
        #expect(figure.figure == "3.0")
        #expect(figure.unit == " / 2.6 Energy Regen")
        #expect(report.kitFloorApplied)
        #expect(report.tier == .a)
    }

    @Test func janeCountsOneOfTwoKitTargetsMet() async throws {
        let board = try await build(1261)
        let targets = try #require(board.report).kitTargets
        #expect(targets.map { BuildOverviewWords.kitStatus($0) } == ["Met", "25 short"])
        #expect(targets.map(\.reason) == ["Guarantees Gnawed Assault crits", "Maxes Passion ATK bonus"])
        #expect(BuildOverviewWords.kitTally(targets) == "1 of 2 met")
    }

    @Test func aMissingFourPieceDocksYixuanFromSSToA() async throws {
        let scene = try #require(PublicFixtureScene(rawValue: "agents-diff-regression"))
        #expect(PublicLink(path: "agents?sheet=build&agent=1371&tab=overview")?.sheet == .build(AgentID(1371), .overview))
        let board = try await build(1371, in: scene)
        let dock = try #require(board.dock)

        #expect(dock.fit == .missing)
        #expect(dock.from == .ss)
        #expect(dock.to == .a)
        #expect(dock.equipped == nil)
        #expect(dock.preferred == ["Yunkui Tales"])
        #expect(BuildOverviewWords.dock(dock, agent: "Yixuan")
            == "Rolls earn SS, but no 4-piece set is on, so the grade caps at A. Wear 4pc Yunkui Tales to lift the cap.")
        #expect(BuildOverviewWords.dockShort(dock) == "4pc dock · SS → A")
    }

    @Test func anOffProfileFourPieceNamesTheWornSet() {
        let dock = BuildBoard.Dock(fit: .offProfile, equipped: "Hormone Punk", preferred: ["Swing Jazz", "Chaos Jazz"],
                                   from: .s, to: .a)
        #expect(BuildOverviewWords.dock(dock, agent: "Miyabi")
            == "Rolls earn S, but 4pc Hormone Punk isn’t one of Miyabi’s sets, so the grade caps at A. Wear 4pc Swing Jazz or Chaos Jazz to lift the cap.")
    }

    @Test func aMetCapTargetReadsCapReachedAndAStatTargetReadsMet() async throws {
        let astra = try await build(1311)
        let owned = try #require(astra.build)
        let cap = try #require(KitRequirement(.atk, target: 3_000, label: "ATK cap", aboveTargetCredit: 0.25))
        let evaluation = try #require(cap.evaluate(owned))
        let target = BuildGrade.KitTarget(requirement: cap, evaluation: evaluation)

        #expect(target.isMet)
        #expect(BuildOverviewWords.kitStatus(target) == "Cap reached")
        let plain = try #require(KitRequirement(.atk, target: 3_000, label: "ATK"))
        let plainTarget = BuildGrade.KitTarget(requirement: plain, evaluation: try #require(plain.evaluate(owned)))
        #expect(BuildOverviewWords.kitStatus(plainTarget) == "Met")
    }

    @Test func theKitCapFixtureOpensAstraWithHerActualCapReached() async throws {
        let scene = try #require(PublicFixtureScene(rawValue: "agents-kit-cap"))
        #expect(scene.link.sheet == .build(AgentID(1311), .overview))
        let astra = try await build(1311, in: scene)
        let target = try #require(astra.report?.kitTargets.first { $0.stat == .atk })
        let figure = BuildOverviewWords.kitFigure(target)

        #expect(figure.figure == "3,500")
        #expect(figure.unit == " / 3,429 ATK")
        #expect(BuildOverviewWords.kitStatus(target) == "Cap reached")
    }

    @Test func theKitFloorNamesTheLiftAndStaysQuietWhenNothingMoves() {
        #expect(BuildOverviewWords.kitFloor(from: .b, to: .a) == "Met kit targets lift B rolls to A.")
        #expect(BuildOverviewWords.kitFloor(from: .a, to: .a) == nil)
    }

    @Test func theKitFloorFixtureShowsNicoleRisingFromBToA() async throws {
        let scene = try #require(PublicFixtureScene(rawValue: "agents-kit-floor"))
        #expect(scene.link.sheet == .build(AgentID(1031), .overview))
        let board = try await build(1031, in: scene)
        let report = try #require(board.report)

        #expect(report.allKitTargetsMet)
        #expect(report.kitFloorApplied)
        #expect(report.tier == .a)
        #expect(BuildOverviewWords.kitFloor(from: BuildGrade.Tier(score: report.discScore), to: report.undockedTier)
            == "Met kit targets lift B rolls to A.")
    }

    @Test func aPartialBuildStillMarksCoreStatsFromTheProfile() async throws {
        let board = try await build(1371, in: .agentsPartial)
        #expect(board.report == nil)
        #expect(board.coreStats == [.hp, .critRate, .critDMG])
    }
}
