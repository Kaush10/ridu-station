import Foundation
@testable import StationCore
import Testing

struct CodexFoundationTests {
    @Test func yixuanCardPlacementUsesCalibratedFaceAndHeadroom() throws {
        let face = try #require(PublicCatalog.bundled.artFace(for: AgentID(1371)))
        #expect(face == AgentArtFace(x: 0.565, y: 0.100, w: 0.100, top: 0.001))
        let placement = try #require(face.placement(image: CGSize(width: 1024, height: 1024),
                                                     in: CGSize(width: 100, height: 100), role: .card))
        #expect(abs(placement.width - 290) < 0.0001)
        #expect(abs(placement.minX - (-113.85)) < 0.0001)
        #expect(abs(placement.minY - 4.71) < 0.0001)
    }

    @Test func specTileAnswersMatchRealPortraitSizes() throws {
        let tile = CGSize(width: 118, height: 178)
        func css(_ id: Int, _ portrait: CGSize) throws -> (size: Double, x: Double, y: Double) {
            let face = try #require(PublicCatalog.bundled.artFace(for: AgentID(id)))
            let rect = try #require(face.placement(image: portrait, in: tile, role: .card))
            func percent(_ value: Double) -> Double { (value * 1000).rounded() / 10 }
            return (percent(rect.width / tile.width), percent(rect.minX / (tile.width - rect.width)),
                    percent(rect.minY / (tile.height - rect.height)))
        }
        let yixuan = try css(1371, CGSize(width: 1484, height: 2048))
        #expect(yixuan == (290.0, 59.9, -1.7))
        let lycaon = try css(1141, CGSize(width: 1836, height: 2480))
        #expect(lycaon == (263.6, 58.1, -2.0))
    }

    @Test func morphRunsEveryRoleValueFromTileToAvatar() throws {
        let face = try #require(PublicCatalog.bundled.artFace(for: AgentID(1261)))
        let portrait = CGSize(width: 1268, height: 1716)
        let frame = CGSize(width: 81, height: 111)
        let tile = try #require(face.placement(image: portrait, in: frame, role: .card))
        let avatar = try #require(face.placement(image: portrait, in: frame, role: .icon))
        #expect(face.placement(image: portrait, in: frame, from: .card, to: .icon, progress: 0) == tile)
        #expect(face.placement(image: portrait, in: frame, from: .card, to: .icon, progress: 1) == avatar)
        #expect(face.placement(image: portrait, in: frame, from: .card, to: .icon, progress: 7) == avatar)
        let widths = try stride(from: 0.0, through: 1, by: 0.1).map {
            try #require(face.placement(image: portrait, in: frame, from: .card, to: .icon, progress: $0)).width
        }
        #expect(widths == widths.sorted())
        let middle = try #require(face.placement(image: portrait, in: frame, from: .card, to: .icon, progress: 0.5))
        let faceY = middle.minY + face.y * middle.height
        #expect(faceY > tile.minY + face.y * tile.height && faceY < avatar.minY + face.y * avatar.height)
    }

    @Test func tallHeadroomShrinksBeforeTheFaceDropsAndIconsAllowTrim() throws {
        let face = AgentArtFace(x: 0.5, y: 0.30, w: 0.2, top: 0)
        let size = CGSize(width: 100, height: 100)
        let card = try #require(face.placement(image: size, in: size, role: .card))
        #expect(abs(card.minY - 5) < 0.0001)
        #expect(abs(card.width - 103.333333) < 0.0001)
        #expect(abs(card.minY + 0.30 * card.height - 36) < 0.0001)
        let hero = try #require(face.placement(image: size, in: size, role: .hero))
        #expect(abs(hero.minY - 5) < 0.0001)
        #expect(abs(hero.minY + 0.30 * hero.height - 42) < 0.0001)
        let icon = try #require(face.placement(image: size, in: size, role: .icon))
        #expect(abs(icon.minY - (-12)) < 0.0001)
    }

    @Test func allBundledAgentsHaveUsableFaceMetadata() throws {
        let agents = PublicCatalog.bundled.agents
        #expect(agents.count == 65)
        for agent in agents {
            let face = try #require(agent.artFace, "Missing face for \(agent.name)")
            let placement = try #require(face.placement(image: CGSize(width: 512, height: 1024),
                                                         in: CGSize(width: 105, height: 150), role: .card))
            #expect(placement.width > 0)
            #expect(placement.minY + face.top * placement.height >= 5 - 0.0001)
        }
    }

    @Test @MainActor func preferencesPersistIndependentlyOfTheSessionAnchor() throws {
        let name = "CodexFoundationTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let prefs = CodexListPreferences(defaults: defaults)
        var session = CodexListSession()
        session.category = .wEngines
        session.scrollAnchors[.codex(.wEngines)] = "14137"
        prefs[layout: .agents] = .ledger
        prefs[layout: .codex(.wEngines)] = .ledger
        prefs[sort: .codex(.wEngines)] = "baseATK"
        let next = CodexListPreferences(defaults: try #require(UserDefaults(suiteName: name)))
        #expect(defaults.string(forKey: "agents.layout.agents") == "ledger")
        #expect(defaults.string(forKey: "codex.layout.wEngines.sort") == "baseATK")
        #expect(next[layout: .codex(.wEngines)] == .ledger)
        #expect(next[sort: .codex(.wEngines)] == "baseATK")
        #expect(next[layout: .bangboos] == .gallery)
        #expect(next[layout: .codex(.bangboos)] == .gallery)
        #expect(session.scrollAnchors[.codex(.wEngines)] == "14137")
        #expect(CodexListSession().scrollAnchors.isEmpty)
    }

    @Test @MainActor func bossAndEngineOptionsPersistUnderTheirCanonicalKeys() throws {
        let name = "CodexFoundationTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let prefs = CodexListPreferences(defaults: defaults)
        #expect(!prefs[equippedOnly: .wEngines])
        prefs[groupBy: .bosses] = "cycle"
        prefs[groupBy: .wEngines] = "specialty"
        prefs[equippedOnly: .wEngines] = true

        #expect(defaults.string(forKey: "codex.groupBy.bosses") == "cycle")
        #expect(defaults.string(forKey: "codex.groupBy.wEngines") == "specialty")
        #expect(defaults.object(forKey: "codex.equippedOnly.wEngines") as? Bool == true)

        let reopened = CodexListPreferences(defaults: try #require(UserDefaults(suiteName: name)))
        #expect(reopened[groupBy: .bosses] == "cycle")
        #expect(reopened[groupBy: .wEngines] == "specialty")
        #expect(reopened[equippedOnly: .wEngines])
        prefs[groupBy: .bosses] = nil
        #expect(reopened[groupBy: .bosses] == nil)
        #expect(reopened[groupBy: .wEngines] == "specialty")
    }

    @Test func countdownAndOldestSavedDateUseServerTime() throws {
        let end = try #require(ISO8601DateFormatter().date(from: "2026-12-05T09:00:00Z"))
        let now = end - 18 * 3600 - 19 * 60
        let cycle = DeadlyAssaultCycleBrief(cycleId: "2026-11-21", startsAt: end - 14 * 86_400, endsAt: end,
                                           artworkURL: nil, selectableBuffs: [], stages: [], savedAt: now)
        #expect(cycle.countdown(at: now, region: .america) == "ENDS SAT 04:00 · 18H 19M")
        #expect(cycle.countdown(at: end - 90_000, region: .america) == "ENDS SAT 04:00 · 1D 1H")
        #expect(cycle.countdown(at: end, region: .asia) == "ENDED SAT 17:00")
        let stamp = now - 86_400
        let zone = ServerRegion.america.timeZone
        #expect(CachedFormatters.shared.savedReference(stamp, timeZone: zone) == "Saved reference · Dec 3 · 09:41")
        #expect(CachedFormatters.shared.codexOfflineReadout(catalogSavedAt: stamp, cycleSavedAt: now, timeZone: zone)
                == "OFFLINE · SAVED THU 09:41")
    }

    @Test func enkaCatalogProvidesOfflineStatsAndBothSignatureRanks() throws {
        let stats = try #require(EnkaTables.bundled.engineMaxLevelStats(id: 14137))
        #expect(stats.baseATK == 743)
        #expect(stats.secondary == StatAmount(.hpPercent, 30))
        let catalog = PublicCatalog.bundled
        #expect(catalog.wEngine(13101)?.signatureAgent == AgentID(1011))
        #expect(catalog.signatureWEngine(of: AgentID(1011))?.name == "Demara Battery Mark II")
        #expect(catalog.signatureWEngine(of: AgentID(1371))?.name == "Qingming Birdcage")
    }

    @Test func upgradeNextRanksOnlyEligibleBuildsAndUsesAgentIDForTies() {
        func grade(rolls: Double, fit: BuildGrade.SetFit = .preferred) -> BuildGrade {
            let slot = BuildGrade.Slot(slot: .one, main: StatAmount(.hp, 2200), reading: .exact([.critRate: 3]),
                                       effectiveRolls: rolls, theoreticalMaxWeightedRolls: 10)
            return .graded(.init(roleClass: .critDPS, slots: [slot], adjustments: [], diagnostics: [], fourPieceFit: fit))
        }
        let eligible = grade(rolls: 6)
        let docked = grade(rolls: 6, fit: .missing)
        let maximum = grade(rolls: 9)
        #expect(isClose(eligible.report?.rollsToNextTier, 0.2))
        #expect(docked.report?.rollsToNextTier == nil)
        #expect(maximum.report?.rollsToNextTier == nil)
        #expect(BuildGrade.closestUpgrades(in: [
            AgentID(1): maximum, AgentID(2): docked, AgentID(3): .noProfile,
            AgentID(4): grade(rolls: 5.9), AgentID(5): eligible, AgentID(6): eligible,
            AgentID(7): grade(rolls: 6.1),
        ]) == [AgentID(7), AgentID(5), AgentID(6)])
    }
}
