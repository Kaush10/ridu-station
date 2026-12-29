import Foundation
import StationCore
import SwiftUI
import Testing
@testable import StationPublicUI

struct BuildBoardTests {
    @Test func discArtworkChangesInvalidateTheDisplayedSlot() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let memo = BuildBoard.Memo()
        let roster = station.agentsBoard
        let agent = AgentID(1311)
        var inputs = station.inputs
        let before = try #require(memo.value(for: inputs, roster: roster, agent: agent, order: []))
        let set = try #require(before.slots.first?.setCatalog)
        let catalog = inputs.catalog
        let data = try JSONEncoder().encode(set)
        var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        fields["iconURL"] = "https://example.test/new-disc.png"
        let changed = try JSONDecoder().decode(DiscSet.self, from: JSONSerialization.data(withJSONObject: fields))
        inputs.catalog = try PublicCatalog(generatedAt: catalog.generatedAt, agents: catalog.agents, wEngines: catalog.wEngines,
                                           bangboos: catalog.bangboos, discSets: catalog.discSets.map { $0.id == set.id ? changed : $0 },
                                           coming: catalog.coming, codes: catalog.codes)
        let after = try #require(memo.value(for: inputs, roster: roster, agent: agent, order: []))
        #expect(after.slots.first?.setCatalog?.iconURL == changed.iconURL)
        #expect(before.slots.first != after.slots.first)
    }

    @Test func supportTracksSelectedSkillsAndApplicableKitGoalsWithoutDiscScores() throws {
        let lucy = AgentID(1151)
        func progress(core: Int, special: Int, attack: Double?, mindscape: Int = 0) throws -> SupportProgress {
            let build = try #require(AgentBuild(agentID: lucy, source: .hoyolab, level: 60, mindscape: mindscape,
                                                engine: nil, discs: [], skills: [.core: core, .special: special],
                                                stats: attack.map { [.atk: $0] } ?? [:]))
            return SupportProgress(build: build, skills: SupportProgress.defaults, profile: AgentBuildProfiles.standard[lucy])
        }
        let capped = try progress(core: 7, special: 12, attack: 2266)
        #expect(capped.complete && capped.goalCount == 3)
        #expect(try !progress(core: 6, special: 12, attack: 2266).complete)
        #expect(try !progress(core: 7, special: 12, attack: 2265).complete)
        #expect(try !progress(core: 7, special: 12, attack: nil).complete)
        #expect(try !progress(core: 7, special: 12, attack: 2266, mindscape: 3).complete)
        #expect(try progress(core: 7, special: 14, attack: 2266, mindscape: 3).complete)
        #expect(try progress(core: 7, special: 16, attack: 2266, mindscape: 5).complete)
    }

    @Test func markingSupportRemovesTheGradeAcrossSurfacesAndUndoRestoresIt() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let astra = AgentID(1311)
        let original = try #require(station.agentsBoard.agent(astra)?.report)
        for agent in station.agentsBoard.agents {
            let eligible = agent.specialty == .support || agent.specialty == .defense || agent.specialty == .stun
            #expect(agent.canMarkSupport == eligible)
        }
        await station.setSupportSkills(SupportProgress.defaults, agent: AgentID(1371))
        #expect(station.inputs.roster?.supportSkills.isEmpty == true)
        await station.setSupportSkills(SupportProgress.defaults, agent: astra)
        let board = try #require(BuildBoard(station.inputs, agent: astra))
        let progress = try #require(board.agent.support)
        #expect(board.state == .support)
        #expect(board.agent.grade == nil && board.report == nil && board.weakest == nil)
        #expect(board.kitTargets == original.kitTargets)
        #expect(board.slots.allSatisfy { $0.grade == nil })
        #expect(station.agentsBoard.gradeOverview.upgradeNext.allSatisfy { $0.agentID != astra })
        #expect(DeckCard(agent: board.agent).tile.supportComplete == progress.complete)
        let deck = AgentsOnDeck(agent: board.agent, inputs: station.inputs)
        guard case .agent(let grade, _, _) = deck.cells else { Issue.record("Expected an agent"); return }
        #expect(grade.supportComplete == progress.complete)
        await station.setSupportSkills([.core], agent: astra)
        #expect(station.agentsBoard.agent(astra)?.support?.skills == [.core])
        await station.setSupportSkills(nil, agent: astra)
        #expect(station.agentsBoard.agent(astra)?.report == original)
    }

    @Test func rareGradeLightLoopsCleanlyAndTheBarFollowsTheLetters() {
        for (tier, period) in [(BuildGrade.Tier.god, 5.2), (.zero, 4.2)] {
            let letters = GradeLightPose(tier: tier, elapsed: 0.58)
            let next = GradeLightPose(tier: tier, elapsed: period + 0.58)
            let bar = GradeLightPose(tier: tier, elapsed: 0.58, delay: 0.28)
            #expect(abs(letters.drift - next.drift) < 0.0001)
            #expect(abs(letters.reflection - next.reflection) < 0.0001)
            #expect(bar.reflection < letters.reflection)
            #expect(letters.glint(at: 0.58) == 1)
            #expect(letters.glint(at: 1.23) == 0)
            #expect(GradeLightPose(tier: tier, elapsed: period).reflection < 0)
            #expect(GradeLightPose(tier: tier, elapsed: period.nextDown).reflection > 1)
        }
    }

    @Test func gradeTicksStartExactlyAtTheirScoringThresholds() {
        for tier in BuildGrade.Tier.allCases {
            #expect(BuildGrade.Tier(score: tier.minimumScore) == tier)
            if tier != .b { #expect(BuildGrade.Tier(score: tier.minimumScore.nextDown) < tier) }
        }
    }

    @Test func skillReadinessExcludesMindscapeBonusesAndRequiresAllReadings() {
        var levels = Dictionary(uniqueKeysWithValues: SkillKind.allCases.map { ($0, 12) })
        levels[.core] = 7
        #expect(BuildReadiness.skills(levels, mindscape: 0) == .maxed)
        #expect(BuildReadiness.skills(levels, mindscape: 3) == .built)
        #expect(BuildReadiness.skills(levels, mindscape: 5) == .training)
        levels[.special] = 14
        levels[.basic] = 14
        #expect(BuildReadiness.skills(levels, mindscape: 5) == .built)
        levels[.core] = 6
        #expect(BuildReadiness.skills(levels, mindscape: 0) == .training)
        levels[.assist] = nil
        #expect(BuildReadiness.skills(levels, mindscape: 0) == .unknown)
    }

    @Test func engineReadinessUsesSpecialtyAndLevelWithoutRequiringDuplicates() {
        func engine(_ level: Int, signature: Bool = false) -> BuildBoard.Engine {
            BuildBoard.Engine(id: 1, name: "Test", rarity: nil, level: level, refinement: 1, art: nil, isSignature: signature)
        }
        #expect(BuildReadiness.weapon(nil, matches: nil) == .missing)
        #expect(BuildReadiness.weapon(engine(60), matches: nil) == .unknown)
        #expect(BuildReadiness.weapon(engine(60), matches: false) == .mismatch)
        #expect(BuildReadiness.weapon(engine(59, signature: true), matches: true) == .training)
        #expect(BuildReadiness.weapon(engine(60), matches: true) == .built)
        #expect(BuildReadiness.weapon(engine(60, signature: true), matches: nil) == .maxed)
    }

    @Test func statsPrecedesDiscsInTheDrawerAndSwipeOrder() {
        #expect(BuildTab.allCases == [.overview, .stats, .discs, .kit])
    }

    @Test func pageMotionTracksFractionalDragsAndReversals() {
        let pages = DrawerPaging(count: 4, index: 1)
        let heights = BuildTab.allCases.map { $0.screenHeight(available: 730) }
        #expect(heights == [216, 216, 148, 112])
        let halfway = pages.position(translation: -200, width: 400)
        #expect(halfway == 1.5)
        #expect(pages.height(at: halfway, heights: heights) == 182)
        #expect(pages.height(at: 2.5, heights: heights) == 130)
        #expect(pages.destination(projected: -240, width: 400) == 2)
        #expect(pages.destination(projected: -80, width: 400) == 1)
        #expect(pages.destination(projected: 280, width: 400) == 0)
        #expect(pages.destination(projected: nil, width: 400) == 1)
        #expect(pages.destination(projected: -1_600, width: 400) == 2)
    }

    @Test func pageEdgesResistAndKeepTheScreenHeightStable() {
        let first = DrawerPaging(count: 4, index: 0)
        let last = DrawerPaging(count: 4, index: 3)
        let leading = first.position(translation: 120, width: 400)
        let trailing = last.position(translation: -120, width: 400)
        #expect(leading < 0 && leading > -0.12)
        #expect(trailing > 3 && trailing < 3.12)
        #expect(first.clamped(leading) == 0)
        #expect(last.clamped(trailing) == 3)
    }

    @Test func tabFlickCanCoastPastTheFingerWhilePreciseScrubsStayPut() {
        let track = DrawerTabTrack(width: 358, count: 4)
        #expect(track.page(at: 89) == 0.5)
        #expect(track.destination(at: 134, velocity: 0) == 1)
        #expect(track.destination(at: 134, velocity: 200) == 1)
        #expect(track.destination(at: 134, velocity: 950) == 2)
        #expect(track.destination(at: 134, velocity: 1_800) == 3)
        #expect(track.destination(at: 224, velocity: -1_800) == 0)
        #expect(track.destination(at: 334, velocity: 4_000) == 3)
        #expect(track.destination(at: -10, velocity: -4_000) == 0)
    }

    @Test func refinementKeyKeepsItsGripAndComesToAFingerPutDownElsewhere() {
        // Five 66-point keys, 2 points apart: a step is 68 and R2 is centred on 101.
        let track = DrawerTabTrack(width: 338, count: 5)
        let held = RefinementSlide(from: 121, to: 121, key: 1, on: track)
        #expect(held.page(on: track) == 1)
        #expect(held.moved(to: 189).page(on: track) == 2)
        #expect(held.moved(to: 150).step(on: track) == 1)
        #expect(held.moved(to: 160).step(on: track) == 2)

        let reached = RefinementSlide(from: 315, to: 305, key: 0, on: track)
        #expect(reached.page(on: track) == 4)
        #expect(reached.moved(to: 101).anchor == 4)
        #expect(reached.moved(to: 900).step(on: track) == 4)
        #expect(reached.moved(to: -40).step(on: track) == 0)
    }

    @Test func refinementKeyStaysOnTheTrackWhileItSpringsToTheFinger() {
        let track = DrawerTabTrack(width: 338, count: 5)
        // Still near R1 when the finger, put down on R5, has already moved half a step back.
        #expect(RefinementSlide.travel(-0.5, from: 0, on: track) == 0)
        #expect(RefinementSlide.travel(-0.5, from: 0.25, on: track) == -0.25)
        #expect(RefinementSlide.travel(-0.5, from: 3, on: track) == -0.5)
        #expect(RefinementSlide.travel(0.5, from: 4, on: track) == 0)
        #expect(RefinementSlide.travel(0.5, from: 3.75, on: track) == 0.25)
        // Past either end the key is on its spring, not the finger.
        #expect(RefinementSlide.travel(0, from: 4.125, on: track) == 0)
        #expect(RefinementSlide.travel(0, from: -0.125, on: track) == 0)
    }

    @Test func discSocketsClearTheEngineAndEachOther() {
        for width: CGFloat in [256, 311, 338, 366] {
            let wheel = DiscWheel(width: width)
            let hub = CGPoint(x: width / 2, y: DiscWheel.height / 2)
            #expect(wheel.disc >= 44)
            for slot in DiscSlot.allCases {
                let point = wheel.center(slot)
                let distance = hypot(point.x - hub.x, point.y - hub.y)
                #expect(distance > (wheel.disc * 1.06 + wheel.hub) / 2)
                #expect(min(point.y, DiscWheel.height - point.y) >= wheel.disc / 2 + 4)
                for other in DiscSlot.allCases where other > slot {
                    let next = wheel.center(other)
                    #expect(hypot(point.x - next.x, point.y - next.y) > wheel.disc * 1.06)
                }
            }
        }
    }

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
        for item in try #require(board.build).discs {
            #expect(board.slot(item.slot)?.setID == item.setID)
        }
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
        #expect(!claret.readout(.overview).contains("+"))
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

    @Test func statsFollowGameOrderAndKeepAvailableZeros() {
        let stats = BuildBoard.Stat.ordered(
            [.etherDMG: 30, .def: 640, .impact: 93, .pen: 27, .hp: 18_865, .critRate: 53, .critDMG: 171.6, .atk: 2_221,
             .anomalyProficiency: 108, .anomalyMastery: 92, .energyRegen: 2.88, .penRatio: 0, .sheerForce: 2_552],
            agent: AgentID(1371), core: [.hp, .critRate, .critDMG], targets: [])

        #expect(stats.map(\.id) == [.hp, .atk, .def, .impact, .critRate, .critDMG, .anomalyMastery, .anomalyProficiency,
                                  .penRatio, .energyRegen, .etherDMG, .pen, .sheerForce])
        #expect(stats.first { $0.id == .penRatio }?.amount.value == 0)
        #expect(stats.filter { $0.detail != nil }.map(\.id) == [.hp, .critRate, .critDMG])
        #expect(stats.first { $0.id == .critDMG }?.detail == .core)
    }

    @Test func discMainAndSubstatBonusesKeepFlatValuesSeparate() async throws {
        let board = try await build(1371)
        #expect(board.discMainAndSubstatBonuses(for: .critDMG).map(BuildFormat.amount) == ["105.6%"])
        #expect(board.discMainAndSubstatBonuses(for: .hp) == [StatAmount(.flatHP, 2_872), StatAmount(.hpPercent, 51)])
        let unbuilt = try await build(1061, in: .agentsUnbuilt)
        #expect(unbuilt.discMainAndSubstatBonuses(for: .atk).isEmpty)
    }

    @Test func statsStackOnNarrowScreensAndAtLargeTextSizes() async throws {
        let board = try await build(1371)
        func height(width: CGFloat, size: DynamicTypeSize) throws -> Int {
            let renderer = ImageRenderer(content: BuildStats(board: board)
                .frame(width: width)
                .environment(\.dynamicTypeSize, size))
            return try #require(renderer.cgImage).height
        }

        let paired = try height(width: 338, size: .large)
        #expect(try height(width: 262, size: .large) > paired * 3 / 2)
        #expect(try height(width: 338, size: .accessibility3) > paired * 3 / 2)
    }

    @Test func yixuanRecommendationIsSeparateFromKitRequirements() async throws {
        let board = try await build(1371)
        #expect(board.stats.first { $0.id == .critRate }?.detail == .recommendation(target: 60, remaining: 7))
        #expect(board.critRecommendation == 60)
        #expect(board.report?.kitTargets.map(\.stat) == [.hp])
        #expect(board.readout(.stats) == "CR 53%")

        let met = BuildBoard.Stat.ordered([.critRate: 65], agent: board.agent.id, core: [], targets: [])
        #expect(met.first?.detail == .recommendation(target: 60, remaining: 0))
    }

    @Test func kitTargetsSupplyMissingValuesAndSupersedeRecommendations() async throws {
        let claret = try await build(1611)
        let targets = try #require(claret.report).kitTargets
        let stats = BuildBoard.Stat.ordered([.def: 2_340], agent: AgentID(1371), core: [.critRate], targets: targets)

        #expect(stats.map(\.amount) == [StatAmount(.def, 2_340), StatAmount(.critRate, 89.8)])
        let crit = try #require(targets.first { $0.stat == .critRate })
        #expect(stats.last?.detail == .kit([crit]))
        #expect(claret.critRecommendation == nil)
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
        let proficiency = board.stats.filter { $0.id == .anomalyProficiency }
        #expect(proficiency.count == 1)
        guard case .kit(let targets) = proficiency.first?.detail else {
            Issue.record("Missing Anomaly Proficiency targets")
            return
        }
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
        #expect(BuildOverviewWords.dock(dock) == "Equip 4 pieces of Yunkui Tales to remove the grade cap.")
        #expect(BuildOverviewWords.dockShort(dock) == "4pc dock · SS → A")
    }

    @Test func anOffProfileFourPieceSuggestsCompatibleSets() {
        let dock = BuildBoard.Dock(fit: .offProfile, equipped: "Hormone Punk", preferred: ["Swing Jazz", "Chaos Jazz"],
                                   from: .s, to: .a)
        #expect(BuildOverviewWords.dock(dock) == "Equip 4 pieces of Swing Jazz or Chaos Jazz to remove the grade cap.")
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
