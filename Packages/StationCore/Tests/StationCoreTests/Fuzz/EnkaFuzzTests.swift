import Foundation
import Testing
@testable import StationCore

@Suite("Enka & StatCalculator Fuzz")
struct EnkaFuzzTests {
    private let calculator = StatCalculator(tables: .bundled)
    private let uid = EnkaFixtures.uid
    private let now = StoreFixtures.now

    @Test func showcaseDecodingRejectsTruncatedNonUTF8AndNonFinitePayloads() throws {
        var rng = SplitMix64(seed: 0xE4CA_0001)
        let constructed = try Fixture.data("Enka/showcase-constructed.json")
        let oracle = try Fixture.data("Enka/showcase-oracle.json")

        var malformed: [Data] = [
            Data(),
            Data([0xFF, 0xFE, 0x00, 0x01]),
            Data([0xFE, 0xFF, 0x00, 0x7B]),
            Data("null".utf8),
            Data("[]".utf8),
            Data("42".utf8),
            Data(#"{"PlayerInfo":null}"#.utf8),
            Data(#"{"PlayerInfo":{"SocialDetail":null}}"#.utf8),
            Data(#"{"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Nickname":"P"}}}}"#.utf8), // missing Level
            Data(String(repeating: "[", count: 256).utf8),
        ]
        malformed += rng.truncated(constructed)
        malformed += rng.truncated(oracle)

        let constructedText = String(decoding: constructed, as: UTF8.self)
        for token in ["NaN", "Infinity", "-Infinity"] {
            let damaged = constructedText.replacingOccurrences(of: #""ttl": 120"#, with: #""ttl": \#(token)"#)
            malformed.append(Data(damaged.utf8))
            let damagedProp = constructedText.replacingOccurrences(of: #""PropertyValue": 46"#,
                                                                   with: #""PropertyValue": \#(token)"#)
            malformed.append(Data(damagedProp.utf8))
        }
        for token in ["1e999", "-1e999"] {
            let damagedTTL = constructedText.replacingOccurrences(of: #""ttl": 120"#, with: #""ttl": \#(token)"#)
            malformed.append(Data(damagedTTL.utf8))
        }

        for data in malformed {
            #expect(throws: EnkaError.malformedResponse) {
                _ = try EnkaShowcase(response: data, uid: uid, calculator: calculator, fetchedAt: now)
            }
        }

        // Valid JSON numbers exceeding Int inside a LossyDecodable property skip only the damaged disc.
        for token in ["1e999", "-1e999"] {
            let damagedProp = constructedText.replacingOccurrences(of: #""PropertyValue": 46"#,
                                                                   with: #""PropertyValue": \#(token)"#)
            let showcase = try EnkaShowcase(response: Data(damagedProp.utf8), uid: uid, calculator: calculator,
                                            fetchedAt: now)
            let ben = try #require(showcase.builds.first { $0.agentID == AgentID(1121) })
            #expect(ben.discs.map(\.slot) == [.six])
            #expect(ben.stats.values.allSatisfy { $0.isFinite })
        }

        // UTF-8 BOM either decodes identically to the baseline or fails with .malformedResponse.
        let baseline = try EnkaShowcase(response: constructed, uid: uid, calculator: calculator, fetchedAt: now)
        do {
            let bomDecoded = try EnkaShowcase(response: Data([0xEF, 0xBB, 0xBF]) + constructed,
                                              uid: uid, calculator: calculator, fetchedAt: now)
            #expect(bomDecoded == baseline)
        } catch EnkaError.malformedResponse {
            // Acceptable if Foundation rejects leading UTF-8 BOM.
        }
    }

    @Test func showcaseDecodingIsolatesCorruptAvatarsAndHandlesAdversarialFields() throws {
        var rng = SplitMix64(seed: 0xE4CA_0002)

        // Mix of valid avatar, unknown agent ID, ID-only stub, unreadable elements, invalid progression,
        // huge skill indices, overflowing skill levels, duplicate disc slots, unknown slots, and >4 substats.
        let validBen: [String: Any] = [
            "Id": 1121,
            "Level": 60,
            "PromotionLevel": 6,
            "TalentLevel": 5,
            "CoreSkillEnhancement": 6,
            "SkillLevelList": [
                ["Index": 0, "Level": 12],
                ["Index": 5, "Level": 6],
                ["Index": -1, "Level": 5],
                ["Index": 4, "Level": 5],
                ["Index": 999_999, "Level": 10],
                ["Index": Int.max, "Level": 1],
                "corrupt-skill-entry",
                NSNull(),
            ],
            "Weapon": ["Id": 13112, "Level": 60, "BreakLevel": 5, "UpgradeLevel": 5],
            "EquippedList": [
                // Valid slot 3 using MainPropertyList with >4 substats and duplicate substats + main stat echo
                [
                    "Slot": 3,
                    "Equipment": [
                        "Id": 31543,
                        "Level": 15,
                        "MainPropertyList": [["PropertyId": 13103, "PropertyValue": 46, "PropertyLevel": 1]],
                        "RandomPropertyList": [
                            ["PropertyId": 13103, "PropertyValue": 15, "PropertyLevel": 1], // same as main -> skipped
                            ["PropertyId": 20103, "PropertyValue": 240, "PropertyLevel": 2],
                            ["PropertyId": 20103, "PropertyValue": 240, "PropertyLevel": 1], // dup -> skipped
                            ["PropertyId": 21103, "PropertyValue": 480, "PropertyLevel": 1],
                            ["PropertyId": 12102, "PropertyValue": 300, "PropertyLevel": 1],
                            ["PropertyId": 11102, "PropertyValue": 300, "PropertyLevel": 1],
                            ["PropertyId": 23203, "PropertyValue": 9, "PropertyLevel": 1], // 5th sub -> capped at 4
                        ],
                    ],
                ],
                // Duplicate slot 3 -> ignored (first slot wins)
                [
                    "Slot": 3,
                    "Equipment": [
                        "Id": 31543,
                        "Level": 0,
                        "MainPropertyList": [["PropertyId": 13103, "PropertyValue": 10, "PropertyLevel": 1]],
                        "RandomPropertyList": [],
                    ],
                ],
                // Unknown slot 0 and huge slot -> skipped without failing avatar
                [
                    "Slot": 0,
                    "Equipment": [
                        "Id": 31543,
                        "Level": 15,
                        "MainPropertyList": [["PropertyId": 13103, "PropertyValue": 46, "PropertyLevel": 1]],
                        "RandomPropertyList": [],
                    ],
                ],
                [
                    "Slot": Int.max,
                    "Equipment": [
                        "Id": 31543,
                        "Level": 15,
                        "MainPropertyList": [["PropertyId": 13103, "PropertyValue": 46, "PropertyLevel": 1]],
                        "RandomPropertyList": [],
                    ],
                ],
                // Valid slot 6 via MainStatList fallback key
                [
                    "Slot": 6,
                    "Equipment": [
                        "Id": 31546,
                        "Level": 15,
                        "MainStatList": [["PropertyId": 13102, "PropertyValue": 1200, "PropertyLevel": 1]],
                        "RandomPropertyList": [],
                    ],
                ],
                "unreadable-disc",
            ],
        ]

        // Avatar with bad weapon (invalid breakLevel) still builds with engine == nil.
        let badWeaponMiyabi: [String: Any] = [
            "Id": 1091,
            "Level": 60,
            "PromotionLevel": 6,
            "TalentLevel": 0,
            "CoreSkillEnhancement": 6,
            "Weapon": ["Id": 14109, "Level": 999, "BreakLevel": -1, "UpgradeLevel": 99],
            "EquippedList": [],
        ]

        // Avatars that must fall into unresolvedAgents without failing the showcase.
        let invalidAvatars: [[String: Any]] = [
            ["Id": 1261, "Level": 0, "PromotionLevel": 1, "TalentLevel": 0, "CoreSkillEnhancement": 0],
            ["Id": 1262, "Level": 61, "PromotionLevel": 6, "TalentLevel": 0, "CoreSkillEnhancement": 0],
            ["Id": 1263, "Level": 60, "PromotionLevel": 7, "TalentLevel": 0, "CoreSkillEnhancement": 0],
            ["Id": 1264, "Level": 60, "PromotionLevel": 6, "TalentLevel": 7, "CoreSkillEnhancement": 0],
            ["Id": 1265, "Level": 60, "PromotionLevel": 6, "TalentLevel": -1, "CoreSkillEnhancement": 0],
            ["Id": 1266, "Level": 60, "PromotionLevel": 6, "TalentLevel": 5, "CoreSkillEnhancement": 0,
             "SkillLevelList": [["Index": 0, "Level": Int.max - 1]]], // overflows with M5 +4 bonus
            ["Id": 1267], // stub ID only
            ["Id": 99999, "Level": 60, "PromotionLevel": 6], // unknown agent
        ]

        let avatarList: [Any] = [validBen, NSNull(), 42, "garbage", [], badWeaponMiyabi] + invalidAvatars
        let root: [String: Any] = [
            "ttl": Int.min,
            "PlayerInfo": [
                "SocialDetail": [
                    "Desc": String(repeating: "界", count: 512),
                    "ProfileDetail": [
                        "Nickname": "Proxy_\(rng.nextUInt64())",
                        "Level": 60,
                        "ProfileId": 0,
                        "CallingCardId": 0,
                        "AvatarId": 2011,
                    ],
                ],
                "ShowcaseDetail": ["AvatarList": avatarList],
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: root, options: .sortedKeys)
        let showcase = try EnkaShowcase(response: data, uid: uid, calculator: calculator, fetchedAt: now)

        #expect(showcase.builds.map(\.agentID) == [AgentID(1121), AgentID(1091)])
        #expect(showcase.builds[0].discs.map(\.slot) == [.three, .six])
        #expect(showcase.builds[0].discs[0].subs.count == 4)
        #expect(showcase.builds[0].skills == [.basic: 16, .core: 6])
        #expect(showcase.builds[1].engine == nil)
        #expect(showcase.unresolvedAgents == [1261, 1262, 1263, 1264, 1265, 1266, 1267, 99999].map { AgentID($0) })
        #expect(showcase.player.profilePictureID == nil)
        #expect(showcase.player.namecardID == nil)
        #expect(showcase.player.mainCharacterID == 2011)
        #expect(showcase.refreshesAt == now) // negative ttl clamped to 0

        let encoded = try JSONEncoder().encode(showcase)
        #expect(try JSONDecoder().decode(EnkaShowcase.self, from: encoded) == showcase)

        // Seeded TTL extremes stay strictly clamped in [now, now + 86_400].
        for ttl in [Int.min, -86_400, -1, 0, 1, 120, 86_400, 86_401, Int.max] {
            var mutated = root
            mutated["ttl"] = ttl
            let payload = try JSONSerialization.data(withJSONObject: mutated, options: .sortedKeys)
            let decoded = try EnkaShowcase(response: payload, uid: uid, calculator: calculator, fetchedAt: now)
            #expect(decoded.refreshesAt >= now)
            #expect(decoded.refreshesAt <= now.addingTimeInterval(86_400))
        }
    }

    @Test func tableParsingRejectsMissingMalformedAndOutOfBoundFiles() throws {
        var rng = SplitMix64(seed: 0xE4CA_0003)
        var baseFiles: [EnkaTableFile: Data] = [:]
        for file in EnkaTableFile.allCases {
            baseFiles[file] = try Fixture.data("Enka/tables-update/\(file.fileName)")
        }
        let baseline = try EnkaTables(files: baseFiles)
        #expect(baseline.agentName(AgentID(9991)) == "Fixture Agent")

        // Every missing file throws EnkaTablesUnreadable naming that exact file.
        for file in EnkaTableFile.allCases {
            var incomplete = baseFiles
            incomplete.removeValue(forKey: file)
            #expect(throws: EnkaTablesUnreadable(file: file)) {
                _ = try EnkaTables(files: incomplete)
            }
        }

        // Truncated, non-UTF8, wrong-root-type, and NaN/Infinity bytes throw for every table file.
        let badPayloads = [Data(), Data([0xFF, 0x00]), Data("null".utf8), Data("[]".utf8),
                           Data("42".utf8), Data(#""text""#.utf8), Data("NaN".utf8)]
        for file in EnkaTableFile.allCases {
            let truncated = rng.truncated(baseFiles[file]!)
            for payload in badPayloads + truncated {
                var files = baseFiles
                files[file] = payload
                #expect(throws: EnkaTablesUnreadable(file: file)) {
                    _ = try EnkaTables(files: files)
                }
            }
        }

        // Exact numeric bounds: largestNumber + 1 and -(largestNumber + 1) rejected; exact bounds accepted.
        let overLimit = EnkaTables.largestNumber + 1
        let overGrowth = EnkaTables.largestGrowth + 1
        let overflowCases: [(EnkaTableFile, String, String)] = [
            (.avatars, #""11101":1000"#, #""11101":\#(overLimit)"#),
            (.avatars, #""11101":1000"#, #""11101":\#(-overLimit)"#),
            (.avatars, #""GrowthProps":{"11101":0"#, #""GrowthProps":{"11101":\#(overGrowth)"#),
            (.avatars, #""GrowthProps":{"11101":0"#, #""GrowthProps":{"11101":\#(-overGrowth)"#),
            (.weapons, #""PropertyValue":50"#, #""PropertyValue":\#(overLimit)"#),
            (.weapons, #""PropertyValue":1000"#, #""PropertyValue":\#(-overLimit)"#),
            (.equipments, #""12102":1000"#, #""12102":\#(overLimit)"#),
            (.weaponLevel, #""EnhanceRate":94090"#, #""EnhanceRate":\#(overLimit)"#),
            (.weaponStar, #""StarRate":44610"#, #""StarRate":\#(overLimit)"#),
            (.weaponStar, #""RandRate":15000"#, #""RandRate":\#(-overLimit)"#),
            (.equipmentLevel, #""EnhanceRate":30000"#, #""EnhanceRate":\#(overLimit)"#),
        ]
        for (file, needle, replacement) in overflowCases {
            var files = baseFiles
            let text = String(decoding: baseFiles[file]!, as: UTF8.self)
            let damaged = text.replacingOccurrences(of: needle, with: replacement)
            #expect(damaged != text)
            files[file] = Data(damaged.utf8)
            #expect(throws: EnkaTablesUnreadable(file: file)) {
                _ = try EnkaTables(files: files)
            }
        }

        // Boundary acceptance: exact largestNumber and largestGrowth decode and compute finite stats.
        var maxFiles = baseFiles
        let maxAvatarText = String(decoding: baseFiles[.avatars]!, as: UTF8.self)
            .replacingOccurrences(of: #""11101":1000"#, with: #""11101":\#(EnkaTables.largestNumber)"#)
            .replacingOccurrences(of: #""GrowthProps":{"11101":0"#,
                                  with: #""GrowthProps":{"11101":\#(EnkaTables.largestGrowth)"#)
        maxFiles[.avatars] = Data(maxAvatarText.utf8)
        let maxTables = try EnkaTables(files: maxFiles)
        let maxProg = try #require(StatCalculator.Progression(level: 60, promotion: 6, coreEnhancement: 6))
        let maxStats = try StatCalculator(tables: maxTables).stats(for: AgentID(9991), progression: maxProg,
                                                                   engine: nil, discs: [])
        #expect(maxStats.values.allSatisfy { $0.isFinite })
    }

    @Test func tableParsingSkipsAdversarialKeysMalformedArrayCountsAndUnsafeIconPaths() throws {
        var files: [EnkaTableFile: Data] = [:]
        for file in EnkaTableFile.allCases {
            files[file] = try Fixture.data("Enka/tables-update/\(file.fileName)")
        }

        var avatars = try #require(JSONSerialization.jsonObject(with: files[.avatars]!) as? [String: Any])
        let template = try #require(avatars["9991"] as? [String: Any])
        // Non-canonical integer keys must be skipped by LossyIntKeyedMap.
        for badKey in ["09992", "+9993", " 9994", "999999999999999999999999", "", "_meta"] {
            avatars[badKey] = template
        }
        // Wrong PromotionProps (5 instead of 6) and CoreEnhancementProps (6 instead of 7) counts must be skipped.
        var shortPromo = template
        shortPromo["PromotionProps"] = [[String: Int]](repeating: [:], count: 5)
        avatars["9995"] = shortPromo
        var shortCore = template
        shortCore["CoreEnhancementProps"] = [[String: Int]](repeating: [:], count: 6)
        avatars["9996"] = shortCore
        files[.avatars] = try JSONSerialization.data(withJSONObject: avatars, options: .sortedKeys)

        var equipments = try #require(JSONSerialization.jsonObject(with: files[.equipments]!) as? [String: Any])
        var suits = try #require(equipments["Suits"] as? [String: Any])
        let unsafeIcons = [
            ("39901", "/ui/zzz/../../etc/passwd"),
            ("39902", "https://evil.example/icon.png"),
            ("39903", "http://enka.network/ui/zzz/icon.png"),
            ("39904", "/other/icon.png"),
            ("39905", "javascript:alert(1)"),
        ]
        for (id, icon) in unsafeIcons {
            suits[id] = ["Name": "EquipmentSuit_39900_name", "SetBonusProps": [:], "Icon": icon]
        }
        suits["39906"] = ["Name": "EquipmentSuit_39900_name", "SetBonusProps": [:], "Icon": "/ui/zzz/IconDisc.png"]
        equipments["Suits"] = suits
        files[.equipments] = try JSONSerialization.data(withJSONObject: equipments, options: .sortedKeys)

        let tables = try EnkaTables(files: files)
        #expect(Set(tables.agents.keys) == [AgentID(9991)])
        for (id, _) in unsafeIcons {
            #expect(tables.discSetIconURL(id: Int(id)!) == nil)
        }
        #expect(tables.discSetIconURL(id: 39906) == URL(string: "https://enka.network/ui/zzz/IconDisc.png"))
    }

    @Test func statCalculatorRandomizedLoadoutsRemainFiniteAndMonotonic() throws {
        var rng = SplitMix64(seed: 0x57A7_CAFE)
        let agentIDs = EnkaTables.bundled.agents.keys.sorted()
        let engineIDs = EnkaTables.bundled.engines.keys.sorted()
        let discSetIDs = EnkaTables.bundled.discSets.keys.sorted()
        let substatList = Array(DiscSlot.substatPool).sorted { $0.rawValue < $1.rawValue }
        #expect(!agentIDs.isEmpty && !engineIDs.isEmpty && !discSetIDs.isEmpty)

        for _ in 0..<120 {
            let agentID = agentIDs[rng.index(agentIDs.count)]
            let level = 1 + rng.index(60)
            let promotion = 1 + rng.index(6)
            let core = rng.index(7)
            let progression = try #require(StatCalculator.Progression(level: level, promotion: promotion,
                                                                      coreEnhancement: core))

            let engine: EquippedEngine?
            if rng.index(3) == 0 {
                engine = nil
            } else {
                let id = engineIDs[rng.index(engineIDs.count)]
                let row = try #require(EnkaTables.bundled.engines[id])
                let engLevel = [1, 10, 20, 30, 40, 50, 60][rng.index(7)]
                let mod = rng.index(6)
                engine = EquippedEngine(id: id, rarity: row.rarity, level: engLevel, modification: mod,
                                        refinement: 1 + rng.index(5))
            }

            var discs: [DriveDisc] = []
            for slot in DiscSlot.allCases where rng.index(2) == 0 {
                let allowed = Array(slot.allowedMainStats).sorted { $0.rawValue < $1.rawValue }
                let mainStat = allowed[rng.index(allowed.count)]
                let mainValue = Double(rng.index(2200)) / (mainStat.isPercent ? 10.0 : 1.0)
                let subCount = rng.index(5)
                var chosenSubs: [DiscSubstat] = []
                var used: Set<StatKind> = [mainStat]
                for _ in 0..<subCount {
                    let stat = substatList[rng.index(substatList.count)]
                    guard used.insert(stat).inserted else { continue }
                    let val = Double(1 + rng.index(500)) / (stat.isPercent ? 10.0 : 1.0)
                    chosenSubs.append(DiscSubstat(StatAmount(stat, val), rolls: .exact(1 + rng.index(6))))
                }
                let setID = discSetIDs[rng.index(discSetIDs.count)]
                if let disc = DriveDisc(slot: slot, setID: setID, rarity: .s, level: rng.index(16),
                                        main: StatAmount(mainStat, mainValue), subs: chosenSubs) {
                    discs.append(disc)
                }
            }

            let stats = try calculator.stats(for: agentID, progression: progression, engine: engine, discs: discs)
            #expect(stats.values.allSatisfy { $0.isFinite })
            #expect((stats[.hp] ?? -1) >= 0)
            #expect((stats[.atk] ?? -1) >= 0)
            #expect((stats[.def] ?? -1) >= 0)
            let encoded = try JSONEncoder().encode(stats)
            #expect(try JSONDecoder().decode(StatSheet.self, from: encoded) == stats)

            // Monotonicity: adding a positive flat ATK disc in slot 2 never lowers ATK.
            if !discs.contains(where: { $0.slot == .two }) {
                let boost = try #require(DriveDisc(slot: .two, setID: discSetIDs[0], rarity: .s, level: 15,
                                                   main: StatAmount(.flatATK, 316), subs: []))
                let boosted = try calculator.stats(for: agentID, progression: progression, engine: engine,
                                                   discs: discs + [boost])
                #expect((boosted[.atk] ?? 0) >= (stats[.atk] ?? 0))
            }
        }
    }

    @Test func statCalculatorSurvivesNonFiniteAndOverflowingDiscValuesWithoutCrashing() throws {
        let maxed = try #require(StatCalculator.Progression(level: 60, promotion: 6, coreEnhancement: 6))
        let extremeValues: [Double] = [
            .nan, .signalingNaN, .infinity, -.infinity,
            1e300, -1e300, .greatestFiniteMagnitude, -.greatestFiniteMagnitude,
            Double(Int.max), Double(Int.min), 1e16, -1e16, 0, -0.0, .leastNonzeroMagnitude,
        ]
        // Include standard agent (Miyabi 1091), Ben Bigger (1121 DEF->ATK), and Rupture agent (Yixuan 1371).
        let targetAgents = [AgentID(1091), AgentID(1121), AgentID(1371)]
        for agentID in targetAgents {
            for value in extremeValues {
                let d1 = try #require(DriveDisc(slot: .one, setID: 31500, rarity: .s, level: 15,
                                                main: StatAmount(.flatHP, value),
                                                subs: [DiscSubstat(StatAmount(.hpPercent, value), rolls: .exact(1)),
                                                       DiscSubstat(StatAmount(.atkPercent, value), rolls: .exact(1)),
                                                       DiscSubstat(StatAmount(.defPercent, value), rolls: .exact(1))]))
                let d2 = try #require(DriveDisc(slot: .two, setID: 31500, rarity: .s, level: 15,
                                                main: StatAmount(.flatATK, value), subs: []))
                let d3 = try #require(DriveDisc(slot: .three, setID: 31500, rarity: .s, level: 15,
                                                main: StatAmount(.flatDEF, value), subs: []))
                let stats = try calculator.stats(for: agentID, progression: maxed, engine: nil, discs: [d1, d2, d3])
                #expect(stats.values.allSatisfy { $0.isFinite }, "agent \(agentID) value \(value)")
                let bytes = try JSONEncoder().encode(stats)
                #expect(try JSONDecoder().decode(StatSheet.self, from: bytes) == stats)
            }
        }

        // Out-of-range progression extremes always return nil.
        for bad in [Int.min, -1, 0, 61, Int.max] {
            #expect(StatCalculator.Progression(level: bad, promotion: 1, coreEnhancement: 0) == nil)
        }
        for bad in [Int.min, -1, 0, 7, Int.max] {
            #expect(StatCalculator.Progression(level: 1, promotion: bad, coreEnhancement: 0) == nil)
        }
        for bad in [Int.min, -1, 7, Int.max] {
            #expect(StatCalculator.Progression(level: 1, promotion: 1, coreEnhancement: bad) == nil)
        }
    }

    #if os(macOS)
    @Test func statCalculatorNeverTrapsProcessOnExtremeDiscAmounts() async {
        await #expect(processExitsWith: .success) {
            let calc = StatCalculator(tables: .bundled)
            let maxed = StatCalculator.Progression(level: 60, promotion: 6, coreEnhancement: 6)!
            for value in [Double.nan, .infinity, -.infinity, 1e300, -1e300, 1e16] {
                let d1 = DriveDisc(slot: .one, setID: 31500, rarity: .s, level: 15,
                                   main: StatAmount(.flatHP, value),
                                   subs: [DiscSubstat(StatAmount(.defPercent, value), rolls: .exact(1))])!
                let d2 = DriveDisc(slot: .two, setID: 31500, rarity: .s, level: 15,
                                   main: StatAmount(.flatATK, value), subs: [])!
                let d3 = DriveDisc(slot: .three, setID: 31500, rarity: .s, level: 15,
                                   main: StatAmount(.flatDEF, value), subs: [])!
                for agent in [AgentID(1121), AgentID(1371)] {
                    let sheet = try calc.stats(for: agent, progression: maxed, engine: nil, discs: [d1, d2, d3])
                    if !sheet.values.allSatisfy(\.isFinite) { exit(1) }
                }
            }
        }
    }
    #endif
}
