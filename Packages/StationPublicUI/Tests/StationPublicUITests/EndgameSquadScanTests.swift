import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct EndgameSquadScanTests {
    @Test func maskedTrialKeepsItsCardLabelAndScansTheMatchingLiveStage() async throws {
        var inputs = try await openScene(.endgame).inputs
        let uid = try #require(inputs.uid)
        inputs.catalog = .bundled
        inputs.archive.endgame = EndgameArchive()
        let opens = inputs.now.addingTimeInterval(-3600)
        let closes = inputs.now.addingTimeInterval(86_400)
        let runs = ["???", "Scorched Horizon", "Etheric Other - Truvia"].map {
            AssaultCycle.Run(boss: $0, stars: 0, score: 0)
        }
        inputs.archive.endgame.recordAssaultRead([.init(id: 34, opens: opens, closes: closes, stars: 0,
                                                        score: 0, runs: runs)], for: uid, readAt: inputs.now)
        let brief = """
        {"cycleId":"current","startsAt":\(opens.timeIntervalSinceReferenceDate),"endsAt":\(closes.timeIntervalSinceReferenceDate),
         "selectableBuffs":[],"stages":[
         {"mode":"adversity","bossName":"Miasma Priest","enemyLevel":70,"weaknesses":["Ether"],"resistances":[],
          "stageMechanic":{"paragraphs":[]},"performanceRule":{"paragraphs":[]},"targetScores":[]},
         {"mode":"trial","bossName":"Newborn Chain - Nameless Kelim","enemyLevel":70,"weaknesses":["Fire"],
          "resistances":["Ice"],"suggestedSpecialty":"Armorer","stageMechanic":{"paragraphs":[]},
          "performanceRule":{"paragraphs":[]},"targetScores":[]},
         {"mode":"trial","bossName":"Phaethon of the Scorched Horizon","enemyLevel":70,"weaknesses":["Wind"],
          "resistances":[],"stageMechanic":{"paragraphs":[]},"performanceRule":{"paragraphs":[]},"targetScores":[]}]}
        """
        inputs.companion.currentAssaultBrief = try JSONDecoder().decode(DeadlyAssaultCycleBrief.self, from: Data(brief.utf8))
        let board = EndgameBoard(inputs)
        let cards = EndgameSquadScanPlanner.primaryBossCards(from: board)
        #expect(cards.map(\.rackLabel).first == "???")
        #expect(cards.last?.rackLabel == "Blasphemer")
        let bosses = EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board)
        let stages = try #require(inputs.companion.currentAssaultBrief?.stages)
        let expected = TeamScoringEngine().boss(for: stages[1])
        #expect(bosses.first?.profile == expected)
        #expect(bosses.first?.weaknesses == [.fire])
        #expect(bosses.dropFirst().first?.weaknesses == [.wind])
        let context = EndgameSquadScanSolveContext(inputs: inputs, board: board)
        let solved = await EndgameSquadScanPlanner.solve(bosses: bosses, pinsByEncounter: [:],
                                                         mode: .ranked, context: context, limit: 1)
        let record = try #require(solved.record)
        let stored = try JSONDecoder().decode(EndgameScanRecord.self, from: JSONEncoder().encode(record))
        let restored = EndgameSquadScanPlanner.restore(record: stored, context: context)
        #expect(restored.bosses.map(\.profile) == bosses.map(\.profile))
        #expect(restored.bosses.first?.rackLabel == "???")
    }

    @Test func entryFoldsAtNineStarsAndStaysProminentUnderNine() async throws {
        let preBattleStation = try await openScene(.endgame)
        let preBattleBoard = EndgameBoard(preBattleStation.inputs)
        #expect(EndgameSquadScanPlanner.canShowEntry(board: preBattleBoard))
        #expect(!EndgameSquadScanPlanner.isFolded(board: preBattleBoard))
        #expect(EndgameSquadScanPlanner.primaryBossCards(from: preBattleBoard).count == 3)

        let clearedStation = try await openScene(.endgameTrophyShare)
        let clearedBoard = EndgameBoard(clearedStation.inputs)
        #expect(EndgameSquadScanPlanner.canShowEntry(board: clearedBoard))
        #expect(EndgameSquadScanPlanner.isFolded(board: clearedBoard))

        let tallyStation = try await openScene(.endgameTallying)
        let tallyBoard = EndgameBoard(tallyStation.inputs)
        #expect(!EndgameSquadScanPlanner.canShowEntry(board: tallyBoard))
    }

    @Test func thisCycleScanProducesDisjointOptionsAndMappedGrades() async throws {
        let station = try await openScene(.endgame)
        let inputs = station.inputs
        let board = EndgameBoard(inputs)
        let bosses = EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board)
        #expect(bosses.count == 3)

        let context = EndgameSquadScanSolveContext(inputs: inputs, board: board)
        let ranked = await EndgameSquadScanPlanner.solve(
            bosses: bosses,
            pinsByEncounter: [:],
            mode: .ranked,
            context: context,
            limit: 10
        )

        #expect(!ranked.deck.options.isEmpty)
        #expect(ranked.deck.options.count <= 10)
        #expect(!ranked.deck.isThinRoster)
        #expect(ranked.deck.mode == .ranked)
        #expect(ranked.record != nil)
        #expect((ranked.record?.options.count ?? 0) <= 3)

        for option in ranked.deck.options {
            #expect(option.squads.count == 3)
            let allIDs = option.squads.flatMap(\.agentIDs)
            #expect(Set(allIDs).count == allIDs.count)
            #expect(allIDs.count == 9)
        }

        let creative = await EndgameSquadScanPlanner.solve(
            bosses: bosses,
            pinsByEncounter: [:],
            mode: .creative,
            context: context,
            limit: 10
        )
        #expect(!creative.deck.options.isEmpty)
        #expect(creative.deck.mode == .creative)

        #expect(EndgameSquadScanGrade(.weak) == .weak)
        #expect(EndgameSquadScanGrade(.weak).word == "WEAK")
        #expect(EndgameSquadScanGrade(.weak).accessibilityLabel == "Weak fit")
        #expect(EndgameSquadScanGrade(.ok).word == "OK")
        #expect(EndgameSquadScanGrade(.good).word == "GOOD")
        #expect(EndgameSquadScanGrade(.great).word == "GREAT")
        #expect(EndgameSquadScanGrade(.excellent).word == "EXCELLENT")
    }

    @Test("EndgameSquadScanGrade preserves .weak instead of collapsing it to .ok")
    func squadScanGradeDoesNotLabelWeakSquadsOK() {
        #expect(EndgameSquadScanGrade(.weak) != .ok)
        #expect(EndgameSquadScanGrade(.weak) == .weak)
        #expect(EndgameSquadScanGrade(.weak).word == "WEAK")
        #expect(EndgameSquadScanGrade(.weak).accessibilityLabel == "Weak fit")
    }

    @Test func pinLockResolvesAroundPinnedAgentAndPreventsConflicts() async throws {
        let station = try await openScene(.endgame)
        let inputs = station.inputs
        let board = EndgameBoard(inputs)
        let bosses = EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board)
        let context = EndgameSquadScanSolveContext(inputs: inputs, board: board)
        let juFufu = AgentID(1391)
        let firstBoss = try #require(bosses.first)
        let secondBoss = try #require(bosses.dropFirst().first)

        #expect(EndgameSquadScanPlanner.canPin(juFufu, to: firstBoss.id, pinsByEncounter: [:], availableIDs: context.rosterAgentIDs))

        let pinned = EndgameSquadScanPlanner.toggledPins(
            agentID: juFufu,
            encounterID: firstBoss.id,
            in: [:],
            availableIDs: context.rosterAgentIDs
        )
        #expect(pinned[firstBoss.id] == [juFufu])
        #expect(!EndgameSquadScanPlanner.canPin(juFufu, to: secondBoss.id, pinsByEncounter: pinned, availableIDs: context.rosterAgentIDs))

        let solved = await EndgameSquadScanPlanner.solve(
            bosses: bosses,
            pinsByEncounter: pinned,
            mode: .ranked,
            context: context,
            limit: 5
        )
        let firstOption = try #require(solved.deck.options.first)
        let pompeySquad = try #require(firstOption.squads.first { $0.id == firstBoss.id })
        #expect(pompeySquad.agentIDs.contains(juFufu))
        #expect(pompeySquad.pinnedAgentIDs == [juFufu])
        #expect(solved.deck.subtitle(for: firstOption) == "Rebuilt around Ju Fufu")

        let otherIDs = firstOption.squads.filter { $0.id != firstBoss.id }.flatMap(\.agentIDs)
        #expect(!otherIDs.contains(juFufu))

        let unpinned = EndgameSquadScanPlanner.toggledPins(
            agentID: juFufu,
            encounterID: firstBoss.id,
            in: pinned,
            availableIDs: context.rosterAgentIDs
        )
        #expect(unpinned.isEmpty)
    }

    @Test func whyPeekBuildsThreePlainEnglishSentencesWithoutNumbers() async throws {
        let station = try await openScene(.endgame)
        let inputs = station.inputs
        let board = EndgameBoard(inputs)
        let bosses = EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board)
        let context = EndgameSquadScanSolveContext(inputs: inputs, board: board)

        let solved = await EndgameSquadScanPlanner.solve(
            bosses: bosses,
            pinsByEncounter: [:],
            mode: .ranked,
            context: context,
            limit: 3
        )
        let topOption = try #require(solved.deck.options.first)
        for squad in topOption.squads {
            #expect(squad.whySentences.count == 3)
            for sentence in squad.whySentences {
                #expect(!sentence.lead.isEmpty)
                #expect(!sentence.detail.isEmpty)
                #expect(sentence.fullText.rangeOfCharacter(from: .decimalDigits) == nil)
            }
        }
    }

    @Test func thinRosterTriggersCalmFallbackBadgeWithoutBlockingDeck() async throws {
        let station = try await openScene(.endgame)
        var inputs = station.inputs
        let board = EndgameBoard(inputs)
        let bosses = EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board)

        let thinAgents = (inputs.roster?.agents?.value ?? []).prefix(5)
        let uid = try #require(inputs.uid)
        var thinArchive = RosterArchive()
        thinArchive.recordAgents(Array(thinAgents), for: uid, readAt: inputs.now)
        inputs.archive.roster = thinArchive

        let context = EndgameSquadScanSolveContext(inputs: inputs, board: board)
        let solved = await EndgameSquadScanPlanner.solve(
            bosses: bosses,
            pinsByEncounter: [:],
            mode: .ranked,
            context: context,
            limit: 10
        )

        #expect(solved.deck.source == .greedyFallback)
        #expect(solved.deck.isThinRoster)
        let option = try #require(solved.deck.options.first)
        #expect(option.squads.count == 3)
        let allAgents = option.squads.flatMap(\.agentIDs)
        #expect(Set(allAgents).count == allAgents.count)
        for squad in option.squads {
            #expect(squad.whySentences.count == 3)
            for sentence in squad.whySentences {
                #expect(sentence.fullText.rangeOfCharacter(from: .decimalDigits) == nil)
            }
        }
    }

    @Test func savedOptionsMatchTheDisplayedScanLimit() async throws {
        let station = try await openScene(.endgame)
        let board = EndgameBoard(station.inputs)
        let bosses = EndgameSquadScanPlanner.defaultBosses(inputs: station.inputs, board: board)
        let context = EndgameSquadScanSolveContext(inputs: station.inputs, board: board)
        let solved = await EndgameSquadScanPlanner.solve(bosses: bosses, pinsByEncounter: [:], mode: .ranked,
                                                   context: context, limit: 1)
        let record = try #require(solved.record)
        #expect(solved.deck.options.count == 1)
        #expect(record.options.map { $0.teams.map(\.agents) } == solved.deck.options.map { $0.squads.map(\.agentIDs) })
    }

    @Test func scanFinishingAfterAProfileSwitchCannotWriteIntoTheNewHistory() async throws {
        let station = try await openScene(.endgame)
        let board = EndgameBoard(station.inputs)
        let context = EndgameSquadScanSolveContext(inputs: station.inputs, board: board)
        let bosses = EndgameSquadScanPlanner.defaultBosses(inputs: station.inputs, board: board)
        let solved = await EndgameSquadScanPlanner.solve(bosses: bosses, pinsByEncounter: [:], mode: .ranked, context: context)
        let record = try #require(solved.record)
        let revision = station.accountRevision
        let other = GameRole(uid: try #require(GameUID(rawValue: "1300002186")), region: .asia, nickname: "Alt", level: 1)
        await station.write { $0.profiles.upsert(other, linkedAccount: nil) }
        await station.selectProfile(other.uid)
        #expect(station.inputs.uid == other.uid)
        await station.recordEndgameScan(record, revision: revision)
        #expect((station.inputs.archive.scanHistory?.records(for: other.uid).count ?? 0) == 0)
    }

    @Test func savedScanHistoryPersistsGroupsByCycleAndRestoresDeck() async throws {
        let station = try await openScene(.endgame)
        let board = EndgameBoard(station.inputs)
        let bosses = EndgameSquadScanPlanner.defaultBosses(inputs: station.inputs, board: board)
        let context = EndgameSquadScanSolveContext(inputs: station.inputs, board: board)

        let solved = await EndgameSquadScanPlanner.solve(
            bosses: bosses,
            pinsByEncounter: [bosses[0].id: [AgentID(1391)]],
            mode: .ranked,
            context: context,
            limit: 10
        )
        let currentRecord = try #require(solved.record)
        await station.recordEndgameScan(currentRecord, revision: station.accountRevision)

        let olderContext = EndgameSquadScanSolveContext(
            cycleID: "1020",
            catalog: context.catalog,
            roster: context.roster,
            bossesByKey: context.bossesByKey,
            remoteArt: context.remoteArt,
            now: context.now.addingTimeInterval(-14 * 86_400)
        )
        let olderSolved = await EndgameSquadScanPlanner.solve(
            bosses: bosses,
            pinsByEncounter: [:],
            mode: .creative,
            context: olderContext,
            limit: 3
        )
        let olderRecord = try #require(olderSolved.record)
        await station.recordEndgameScan(olderRecord, revision: station.accountRevision)

        let groups = EndgameSquadScanPlanner.savedGroups(inputs: station.inputs, board: board)
        #expect(groups.thisCycle.count == 1)
        #expect(groups.earlierCycles.count == 1)
        #expect(groups.thisCycle.first?.cycle.id == currentRecord.cycle.id)
        #expect(groups.earlierCycles.first?.cycle.id == "1020")

        let restored = EndgameSquadScanPlanner.restore(record: currentRecord, context: context)
        #expect(restored.isRestoredFromHistory)
        #expect(restored.mode == .ranked)
        #expect(restored.options.count == currentRecord.options.count)
        #expect(restored.pinsByEncounter[bosses[0].id] == [AgentID(1391)])
        let restoredFirst = try #require(restored.options.first)
        #expect(restoredFirst.squads.count == 3)
        #expect(restoredFirst.squads.allSatisfy { $0.whySentences.count == 3 })
    }

    @Test func guestIsSentToSignInAndHasNothingToCelebrateOrSave() async throws {
        let inputs = try await openScene(.endgameColdStart).inputs
        let board = EndgameBoard(inputs)
        let bosses = EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board)
        let context = EndgameSquadScanSolveContext(inputs: inputs, board: board)
        #expect(bosses.count == 3)

        let gap = try #require(EndgameSquadScanPlanner.rosterGap(inputs: inputs, context: context))
        #expect(gap == .signIn)
        #expect(gap.keyTitle == "Sign in")

        for mode in EndgameSquadScanMode.allCases {
            let solved = await EndgameSquadScanPlanner.solve(bosses: bosses, pinsByEncounter: [:], mode: mode, context: context)
            #expect(solved.deck.options.isEmpty)
            #expect(solved.record == nil)
        }
    }

    @Test func linkedAccountWithoutAgentsIsOfferedTheStepItsReadStateNeeds() async throws {
        var inputs = try await openScene(.endgame).inputs
        let uid = try #require(inputs.uid)
        func gap() -> EndgameSquadScanRosterGap? {
            EndgameSquadScanPlanner.rosterGap(
                inputs: inputs, context: EndgameSquadScanSolveContext(inputs: inputs, board: EndgameBoard(inputs)))
        }
        #expect(gap() == nil)

        let agents = try #require(inputs.roster?.agents?.value)
        inputs.archive.roster = RosterArchive()
        #expect(gap() == .refreshHoYoLAB)
        inputs.archive.roster.recordAgents([], for: uid, readAt: inputs.now)
        #expect(gap() == .refreshHoYoLAB)

        inputs.isReading = true
        #expect(gap() == .reading)
        #expect(gap()?.keyTitle == nil)
        inputs.isReading = false

        inputs.gate = .paused(.sessionExpired(retcode: -100), since: inputs.now)
        #expect(gap() == .signIn)
        inputs.gate = .paused(.captchaRequired(retcode: 1034), since: inputs.now)
        #expect(gap() == .verify)
        inputs.gate = .paused(.chroniclePrivate(retcode: 10102), since: inputs.now)
        #expect(gap() == .chroniclePrivate)
        inputs.gate = .retryLater(.offline, at: inputs.now)
        #expect(gap() == .refreshHoYoLAB)

        // One known agent is a real roster, whatever the gate says about the next read.
        inputs.archive.roster = RosterArchive()
        inputs.archive.roster.recordAgents(Array(agents.prefix(1)), for: uid, readAt: inputs.now)
        #expect(gap() == nil)
    }

    @Test func showcaseOnlyAccountScansOnceItsShowcaseLoads() async throws {
        let station = try await openScene(.agentsEnkaOnly)
        func gap(_ inputs: PublicInputs) -> EndgameSquadScanRosterGap? {
            EndgameSquadScanPlanner.rosterGap(
                inputs: inputs, context: EndgameSquadScanSolveContext(inputs: inputs, board: EndgameBoard(inputs)))
        }
        #expect(!station.inputs.account.isLinked)
        #expect(gap(station.inputs) == .refreshShowcase)

        var unread = station.inputs
        unread.agentReads.isReading = true
        #expect(gap(unread) == .reading)
        unread.agentReads.isReading = false
        unread.agentReads.showcaseError = .offline
        #expect(gap(unread) == .refreshShowcase)
        unread.agentReads.showcaseError = .playerNotFound
        #expect(gap(unread) == .signIn)

        await station.refreshShowcase()
        let inputs = station.inputs
        #expect(gap(inputs) == nil)
        let board = EndgameBoard(inputs)
        let solved = await EndgameSquadScanPlanner.solve(
            bosses: EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board), pinsByEncounter: [:], mode: .ranked,
            context: EndgameSquadScanSolveContext(inputs: inputs, board: board))
        let option = try #require(solved.deck.options.first)
        #expect(option.squads.contains { !$0.agents.isEmpty })
        #expect(solved.record != nil)
    }

    @Test func savedScansLeaveOutTheEmptySquadsEarlierVersionsStored() async throws {
        let station = try await openScene(.endgame)
        let board = EndgameBoard(station.inputs)
        let bosses = EndgameSquadScanPlanner.defaultBosses(inputs: station.inputs, board: board)
        let context = EndgameSquadScanSolveContext(inputs: station.inputs, board: board)
        let empty = try EndgameTeamAllocator(scorer: TeamScoringEngine(catalog: context.catalog)).allocate(
            roster: AgentRoster(), encounters: bosses.map { .init(id: $0.id, profile: $0.profile) })
        let record = try #require(empty.assaultRecord(
            cycleID: context.cycleID, rooms: bosses.map { .init(id: $0.id, bossName: $0.name, pins: []) },
            mode: .ranked, scannedAt: context.now))
        #expect(record.options.count == 1)
        #expect(record.options.allSatisfy { $0.teams.allSatisfy(\.agents.isEmpty) })

        await station.recordEndgameScan(record, revision: station.accountRevision)
        let uid = try #require(station.inputs.uid)
        #expect(station.inputs.archive.scanHistory?.records(for: uid).count == 1)
        #expect(EndgameSquadScanPlanner.savedGroups(inputs: station.inputs, board: board).isEmpty)
    }

    @Test func savedScanFillsOnlyTheBossesStillWaitingForARun() async throws {
        let station = try await openScene(.endgamePartial)
        let inputs = station.inputs
        #expect(station.endgameBoard.savedSquads.isEmpty)

        let record = try await scan(inputs)
        await station.recordEndgameScan(record, revision: station.accountRevision)
        let saved = station.endgameBoard.savedSquads

        // Pompey already has a run this cycle, so its card keeps the real team.
        #expect(Set(saved.keys) == ["Dead End Butcher", "Typhon Destroyer"])
        let butcher = try #require(saved["Dead End Butcher"])
        let typhon = try #require(saved["Typhon Destroyer"])
        #expect(butcher.squad.agentIDs == record.options[0].teams[1].agents)
        #expect(typhon.squad.agentIDs == record.options[0].teams[2].agents)
        #expect(butcher.lineup.agents.count == 3)
        #expect(butcher.record == record)

        // The grade on the card is the one the reopened scan shows.
        let reopened = EndgameSquadScanPlanner.restore(
            record: butcher.record, context: EndgameSquadScanSolveContext(inputs: station.inputs, board: station.endgameBoard))
        #expect(reopened.options.first?.squads[1] == butcher.squad)
    }

    @Test func savedSquadNeverCoversAnActualRun() async throws {
        var inputs = try await openScene(.endgame).inputs
        let uid = try #require(inputs.uid)
        inputs.archive.recordScan(try await scan(inputs), for: uid)
        let board = EndgameBoard(inputs)
        #expect(EndgameSquadScanPlanner.savedGroups(inputs: inputs, board: board).thisCycle.count == 1)
        #expect(board.savedSquads.isEmpty)
    }

    @Test func savedSquadIgnoresOtherAccountsAndOtherCycles() async throws {
        let inputs = try await openScene(.endgamePartial).inputs
        let uid = try #require(inputs.uid)
        let otherUID = try #require(GameUID(rawValue: "1300002186"))

        var otherAccount = inputs
        otherAccount.archive.recordScan(try await scan(inputs), for: otherUID)
        #expect(EndgameBoard(otherAccount).savedSquads.isEmpty)

        var lastCycle = inputs
        lastCycle.archive.recordScan(try await scan(inputs, cycleID: "1022"), for: uid)
        #expect(EndgameBoard(lastCycle).savedSquads.isEmpty)

        // A cycle id can repeat as "current", so the scan's own date has to fall inside the cycle too.
        var beforeOpening = inputs
        beforeOpening.archive.recordScan(try await scan(inputs, at: america(11, 21, 3, 59)), for: uid)
        #expect(EndgameBoard(beforeOpening).savedSquads.isEmpty)
    }

    @Test func customScanOfAnotherBossNeverReplacesTheCycleScan() async throws {
        var inputs = try await openScene(.endgamePartial).inputs
        let uid = try #require(inputs.uid)
        let board = EndgameBoard(inputs)
        var bosses = EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board)
        let other = try #require(EndgameSquadScanPlanner.availableBosses(inputs: inputs, board: board).last)
        #expect(!bosses.map(\.name).contains(other.name))
        // The custom sheet swaps the boss and keeps the room id.
        bosses[2] = EndgameSquadScanBoss(
            id: bosses[2].id, name: other.name, shortName: other.shortName, weaknesses: other.weaknesses,
            resistances: other.resistances, art: other.art, suggestedSpecialty: other.suggestedSpecialty,
            profile: other.profile)
        inputs.archive.recordScan(try await scan(inputs, bosses: bosses, at: inputs.now.addingTimeInterval(60)), for: uid)
        #expect(EndgameBoard(inputs).savedSquads.isEmpty)

        let cycleScan = try await scan(inputs)
        inputs.archive.recordScan(cycleScan, for: uid)
        let saved = EndgameBoard(inputs).savedSquads
        #expect(saved.count == 2)
        #expect(saved.values.allSatisfy { $0.record == cycleScan })
    }

    @Test func savedSquadSkipsARoomTheRosterCouldNotFill() async throws {
        var inputs = try await openScene(.endgamePartial).inputs
        let uid = try #require(inputs.uid)
        let juFufu = try #require(inputs.roster?.agents?.value.first { $0.id == AgentID(1391) })
        inputs.archive.roster = RosterArchive()
        inputs.archive.roster.recordAgents([juFufu], for: uid, readAt: inputs.now)
        let bosses = EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: EndgameBoard(inputs))
        inputs.archive.recordScan(try await scan(inputs, pins: [bosses[1].id: [juFufu.id]]), for: uid)

        let saved = EndgameBoard(inputs).savedSquads
        #expect(Set(saved.keys) == ["Dead End Butcher"])
        #expect(saved["Dead End Butcher"]?.squad.agentIDs == [AgentID(1391)])
    }

    private func scan(_ inputs: PublicInputs, bosses: [EndgameSquadScanBoss]? = nil,
                      pins: [String: Set<AgentID>] = [:], cycleID: String? = nil,
                      at date: Date? = nil) async throws -> EndgameScanRecord {
        let board = EndgameBoard(inputs)
        let live = EndgameSquadScanSolveContext(inputs: inputs, board: board)
        let context = EndgameSquadScanSolveContext(
            cycleID: cycleID ?? live.cycleID, catalog: live.catalog, roster: live.roster, bossesByKey: live.bossesByKey,
            remoteArt: live.remoteArt, now: date ?? live.now)
        let solved = await EndgameSquadScanPlanner.solve(
            bosses: bosses ?? EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board),
            pinsByEncounter: pins, mode: .ranked, context: context, limit: 3)
        return try #require(solved.record)
    }
}
