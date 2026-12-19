import Foundation
import Testing
@testable import StationCore

@Suite("HoYoLAB Wire, Cookie & Secret Fuzz")
struct HoYoLABFuzzTests {
    private let role = HoYoLABFixtures.america

    @Test func cookieJarFuzzEnforcesAllowlistHeaderSafetyAndAccountIsolation() throws {
        var rng = SplitMix64(seed: 0xC00C_1E55)
        let prefixes = ["", "Cookie: ", "COOKIE:", "cOoKiE:   ", "  \t "]
        let extras = ["_HYVUUID=dropme", "mi18nLang=en-us", "DEVICEFP=secret", "badpair", "=emptykey", "ltoken_v2="]

        for _ in 0..<80 {
            let uid = String(100_000_000 + rng.index(899_999_999))
            let ltoken = "v2_tok_\(rng.nextUInt64())"
            let ctoken = "v2_ct_\(rng.nextUInt64())"
            let mid = "mid_\(rng.index(100_000))"
            var pairs = [
                "ltoken_v2=\(ltoken)",
                "ltuid_v2=\(uid)",
                "cookie_token_v2=\(ctoken)",
                "account_mid_v2=\(mid)",
                "account_id_v2=\(uid)",
                "ltoken_v2=duplicate_should_lose",
            ]
            pairs.append(extras[rng.index(extras.count)])
            pairs.append(extras[rng.index(extras.count)])
            // Shuffle deterministically, keeping first ltoken_v2 before duplicate.
            let firstToken = pairs.removeFirst()
            for i in pairs.indices.reversed() { pairs.swapAt(i, rng.index(i + 1)) }
            pairs.insert(firstToken, at: 0)

            let header = prefixes[rng.index(prefixes.count)] + pairs.joined(separator: "; ")
            let jar = try #require(HoYoLABCookieJar(cookieHeader: header))
            #expect(jar.accountID.rawValue == uid)
            #expect(jar.canRedeemCodes)
            #expect(jar.headerValue.contains("ltoken_v2=\(ltoken)"))
            #expect(!jar.headerValue.contains("duplicate_should_lose"))
            #expect(!jar.headerValue.contains("_HYVUUID"))
            #expect(!jar.headerValue.contains("DEVICEFP"))
            #expect(HoYoLABCookieJar(storedForm: jar.storedForm) == jar)
            #expect(jar.merging(cookieHeader: jar.headerValue) == jar)
            #expect(jar.sessionFingerprint.count == 64)

            // Redaction invariant: tokens never leak into descriptions or mirror.
            for rendered in [String(describing: jar), String(reflecting: jar)] {
                #expect(!rendered.contains(ltoken))
                #expect(!rendered.contains(ctoken))
                #expect(!rendered.contains(mid))
            }
        }

        // Control bytes (CRLF, NUL, DEL) in cookie values must be rejected to prevent header injection.
        let injectedHeaders = [
            "ltoken_v2=abc\r\nX-Injected: 1; ltuid_v2=200000042",
            "ltoken_v2=abc\nSet-Cookie: evil=1; ltuid_v2=200000042",
            "ltoken_v2=abc\0def; ltuid_v2=200000042",
            "ltoken_v2=abc\u{007F}def; ltuid_v2=200000042",
            "ltoken_v2=abc; ltuid_v2=200000042\r\nEvil: 1",
        ]
        for header in injectedHeaders {
            #expect(HoYoLABCookieJar(cookieHeader: header) == nil, "header should be rejected: \(header.debugDescription)")
        }

        // Control bytes in an optional redemption cookie drop only that cookie.
        let partialInjected = try #require(HoYoLABCookieJar(
            cookieHeader: "ltoken_v2=clean; ltuid_v2=200000042; cookie_token_v2=bad\r\nX: 1; account_id_v2=200000042"
        ))
        #expect(!partialInjected.canRedeemCodes)
        #expect(!partialInjected.headerValue.contains("\r") && !partialInjected.headerValue.contains("\n"))

        // Cross-account v1/v2 login isolation: mismatched v1 ltuid is stripped from a v2 jar.
        let mixedVersions = try #require(HoYoLABCookieJar(
            cookieHeader: "ltoken_v2=v2tok; ltuid_v2=200000042; ltoken=v1other; ltuid=999999999; account_id=999999999; cookie_token=v1ct"
        ))
        #expect(mixedVersions.accountID.rawValue == "200000042")
        #expect(!mixedVersions.headerValue.contains("v1other"))
        #expect(!mixedVersions.headerValue.contains("999999999"))
        #expect(!mixedVersions.canRedeemCodes)

        // Account ID boundary validation.
        for badID in ["", "-1", "+123", "123456789012345678901", "20000 0042", "٢٠٢٦", "abc", "123\n456"] {
            #expect(HoYoLABAccountID(rawValue: badID) == nil)
            #expect(HoYoLABCookieJar(cookieHeader: "ltoken_v2=tok; ltuid_v2=\(badID)") == nil)
        }
        #expect(HoYoLABAccountID(rawValue: "123\n") == nil)
        #expect(HoYoLABAccountID(rawValue: "12345678901234567890") != nil)
    }

    @Test func dynamicSecretFuzzProducesValidDeterministicHeaders() {
        var rng = SplitMix64(seed: 0xD5_5EC0)
        let hex = Set("0123456789abcdef")

        for _ in 0..<128 {
            let seconds = Int(rng.index(2_500_000_000)) - 200_000_000
            let frac = rng.nextUnitDouble()
            let instant = Date(timeIntervalSince1970: Double(seconds) + frac)
            let rawNonce = UInt32(truncatingIfNeeded: rng.nextUInt64())

            let ds = HoYoLABDynamicSecret(now: { instant }, nonce: { rawNonce })
            let first = ds.header()
            let second = ds.header()
            #expect(first == second)

            let parts = first.split(separator: ",", omittingEmptySubsequences: false)
            #expect(parts.count == 3)
            #expect(parts[0] == String(Int(instant.timeIntervalSince1970)))
            #expect(parts[1].count == 6 && parts[1].allSatisfy(hex.contains))
            #expect(parts[2].count == 32 && parts[2].allSatisfy(hex.contains))

            // High byte of nonce is masked to 24 bits.
            let masked = HoYoLABDynamicSecret(now: { instant }, nonce: { rawNonce & 0xFF_FFFF }).header()
            #expect(first == masked)
        }
    }

    @Test func polychromeLedgerWireAndMonthIDFuzz() async throws {
        // MonthID wire validation rejects signed, non-ASCII, and out-of-range strings.
        for bad in ["", "20261", "2026011", "202600", "202613", "199912", "000001",
                    "2026+1", "2026+9", "2026-1", "+20261", "2026 1", "٢٠٢٦٠١", "2026ab"] {
            #expect(PolychromeLedger.MonthID(wireValue: bad) == nil, "should reject \(bad)")
        }
        var rng = SplitMix64(seed: 0x1ED6_E400)
        for _ in 0..<64 {
            let year = 2000 + rng.index(8000)
            let month = 1 + rng.index(12)
            let id = try #require(PolychromeLedger.MonthID(year: year, month: month))
            #expect(PolychromeLedger.MonthID(wireValue: id.wireValue) == id)
        }

        // Malformed data_month or missing PolychromesData yields .request(.decodeError).
        let baseFixture = try Fixture.text("HoYoLAB/ledger-month-info.json")
        for badMonth in ["2026+1", "202613", "199912", "", "not-a-month"] {
            let body = baseFixture.replacingOccurrences(of: #""data_month":"202612""#,
                                                        with: #""data_month":"\#(badMonth)""#)
            let client = HoYoLABFixtures.client(StubServer { _ in .json(body) })
            #expect(await client.polychromeLedger(for: role) == .unavailable(.request(.decodeError)))
        }

        let noPolychromes = baseFixture.replacingOccurrences(of: "PolychromesData", with: "OtherCurrency")
        let missingPolyClient = HoYoLABFixtures.client(StubServer { _ in .json(noPolychromes) })
        #expect(await missingPolyClient.polychromeLedger(for: role) == .unavailable(.request(.decodeError)))

        // Non-finite string percents reject the payload cleanly.
        for token in ["NaN", "Infinity", "-Infinity", "inf", "-inf", "1e999", "not-a-number"] {
            let body = baseFixture.replacingOccurrences(of: #""31.21""#, with: #""\#(token)""#)
            let client = HoYoLABFixtures.client(StubServer { _ in .json(body) })
            #expect(await client.polychromeLedger(for: role) == .unavailable(.noData))
        }

        // Mixed valid & invalid optional_month drops bad entries and sorts valid months.
        let mixedMonths = baseFixture.replacingOccurrences(
            of: #"["202610","202611","202612"]"#,
            with: #"["202612","2026+1","bad","202610","199912","202611"]"#
        )
        let mixedClient = HoYoLABFixtures.client(StubServer { _ in .json(mixedMonths) })
        if case .available(let month) = await mixedClient.polychromeLedger(for: role) {
            #expect(month.availableMonths.map(\.wireValue) == ["202610", "202611", "202612"])
            #expect(month.sources.allSatisfy { $0.percent.isFinite })
        } else {
            Issue.record("Expected valid ledger month when optional_month contains ignorable entries")
        }
    }

    @Test func todaySnapshotWireAndExtremePassExpiryBounds() async throws {
        let baseNote = try Fixture.text("HoYoLAB/note.json")

        // Numeric exp_time, missing optional weekly tasks, unknown sale/card states all decode cleanly.
        let variant = """
        {"retcode":0,"message":"OK","data":{
         "energy":{"progress":{"max":240,"current":0},"restore":0},
         "vitality":{"max":400,"current":0},
         "vhs_sale":{"sale_state":"FutureSaleState"},
         "card_sign":"CardSignDone",
         "weekly_task":null,
         "bounty_commission":null,
         "member_card":{"is_open":true,"member_card_state":"FutureState","exp_time":86400}
        }}
        """
        let variantClient = HoYoLABFixtures.client(StubServer { _ in .json(variant) })
        let snap = try await variantClient.today(for: role)
        #expect(snap.videoStore == nil)
        #expect(snap.scratchCard == .scratched)
        #expect(snap.riduWeekly == nil && snap.lostVoidBounty == nil)
        #expect(snap.memberCard.claimedToday == nil)
        #expect(snap.memberCard.isActive)

        // Negative battery current or malformed string exp_time must throw .decodeError.
        for bad in [
            baseNote.replacingOccurrences(of: #""current":182"#, with: #""current":-1"#),
            baseNote.replacingOccurrences(of: #""exp_time":"1592340""#, with: #""exp_time":"not-seconds""#),
            baseNote.replacingOccurrences(of: #""exp_time":"1592340""#, with: #""exp_time":null"#),
        ] {
            let client = HoYoLABFixtures.client(StubServer { _ in .json(bad) })
            await #expect(throws: HoYoLABError.decodeError) { try await client.today(for: role) }
        }

        // Direct InterKnotPass.daysLeft and MemberCard.polychromesRemaining must never trap on extreme Dates.
        let now = StoreFixtures.now
        let extremeDates: [Date] = [
            .distantPast,
            now.addingTimeInterval(-1),
            now,
            now.addingTimeInterval(1),
            now.addingTimeInterval(86_399),
            now.addingTimeInterval(86_400),
            .distantFuture,
            Date(timeIntervalSince1970: 1e30),
            Date(timeIntervalSince1970: .infinity),
            Date(timeIntervalSince1970: -.infinity),
        ]
        for expiry in extremeDates {
            let pass = TodaySnapshot.InterKnotPass.active(expiresAt: expiry)
            let days = pass.daysLeft(at: now)
            if expiry <= now || !expiry.timeIntervalSince1970.isFinite {
                #expect(days == nil)
            } else {
                #expect((days ?? -1) >= 0)
            }
            let snapshot = TodaySnapshot(
                uid: role.uid, readAt: now, battery: StoreFixtures.today(engagement: 0, at: now).battery,
                engagement: .init(current: 0, max: 400), scratchCard: .available, videoStore: nil,
                interKnotPass: pass, riduWeekly: nil, lostVoidBounty: nil, memberCardClaimedToday: false
            )
            #expect(snapshot.memberCard.polychromesRemaining >= 0)
        }
    }

    @Test func gameRolesRosterBangbooAndAccountStatsWireFuzz() async throws {
        var rng = SplitMix64(seed: 0x401E_57A7)

        // GameRoles filters mismatched game_biz, mismatched region/prefix, and invalid UIDs.
        let rolesPayload = """
        {"retcode":0,"message":"OK","data":{"list":[
         {"game_biz":"nap_global","region":"prod_gf_us","game_uid":"1000000042","nickname":"US","level":60},
         {"game_biz":"nap_global","region":"prod_gf_eu","game_uid":"1000000042","nickname":"WrongRegion","level":60},
         {"game_biz":"hk4e_global","region":"prod_gf_us","game_uid":"1000000042","nickname":"WrongBiz","level":60},
         {"game_biz":"nap_global","region":"prod_gf_jp","game_uid":"1300000099","nickname":"JP","level":55},
         {"game_biz":"nap_global","region":"prod_gf_us","game_uid":"100042","nickname":"ShortUID","level":10},
         {"game_biz":"nap_global","region":"prod_gf_sg","game_uid":"1700000001","nickname":"TW","level":1}
        ]}}
        """
        let rolesClient = HoYoLABFixtures.client(StubServer { _ in .json(rolesPayload) })
        let roles = try await rolesClient.gameRoles()
        #expect(roles.map(\.uid.rawValue) == ["1000000042", "1300000099", "1700000001"])
        #expect(roles.map(\.region) == [.america, .asia, .twHKMO])

        // GameUID.validateGlobal fuzzing across prefixes, lengths, whitespace, and non-ASCII digits.
        for prefix in ["10", "13", "15", "17"] {
            let suffix = String(format: "%08d", rng.index(100_000_000))
            let padded = "  \(prefix)\(suffix.prefix(4)) \(suffix.suffix(4))\n"
            guard case .success(let valid) = GameUID.validateGlobal(padded) else {
                Issue.record("Expected valid global UID for \(padded)")
                continue
            }
            #expect(valid.rawValue == prefix + suffix)
            #expect(valid.region != nil)
        }
        for bad in ["", "   ", "abc", "100000004a", "١٠00000042", "100000004", "10000000421", "1900000042", "0000000000"] {
            if case .success = GameUID.validateGlobal(bad) {
                Issue.record("Expected failure for UID \(bad)")
            }
        }

        // Bangboo and AccountStats mutations + non-HTTPS URL stripping.
        let bangbooPayload = """
        {"retcode":0,"message":"OK","data":{"list":[
         {"id":\(Int.min),"name":"","rarity":"?","level":0,"star":0},
         {"id":\(Int.max),"name":"\(String(repeating: "邦", count: 512))","rarity":"SS","level":999,"star":99}
        ]}}
        """
        let bangboos = try await HoYoLABFixtures.client(StubServer { _ in .json(bangbooPayload) }).bangboos(for: role)
        #expect(bangboos.count == 2)
        #expect(bangboos.allSatisfy { $0.rarity == nil })
        #expect(try JSONDecoder().decode([HoYoLABBangboo].self, from: JSONEncoder().encode(bangboos)) == bangboos)

        let indexFixture = try Fixture.text("HoYoLAB/index.json")
        for unsafeURL in ["http://insecure.example/a.png", "javascript:alert(1)", "file:///etc/passwd", "not a url"] {
            let body = indexFixture.replacingOccurrences(of: #""cur_head_icon_url":"""#,
                                                         with: #""cur_head_icon_url":"\#(unsafeURL)""#)
            let stats = try await HoYoLABFixtures.client(StubServer { _ in .json(body) }).accountStats(for: role)
            #expect(stats.avatarURL == nil, "unsafe URL leaked: \(unsafeURL)")
        }

        // Truncated/wrong-type responses for gameRoles, bangboos, accountStats throw .decodeError.
        for fixturePath in ["HoYoLAB/game-roles.json", "HoYoLAB/buddy-info.json", "HoYoLAB/index.json"] {
            let bytes = try Fixture.data(fixturePath)
            for broken in rng.truncated(bytes) + [Data(#"{"retcode":0,"data":[]}"#.utf8)] {
                let client = HoYoLABFixtures.client(StubServer { _ in .json(200, broken) })
                await #expect(throws: HoYoLABError.decodeError) { try await client.gameRoles() }
                await #expect(throws: HoYoLABError.decodeError) { try await client.bangboos(for: role) }
                await #expect(throws: HoYoLABError.decodeError) { try await client.accountStats(for: role) }
            }
        }
    }

    @Test func endgameCyclesAndNotoriousHuntWireAndCodableFuzz() async throws {
        var rng = SplitMix64(seed: 0xE4D6_A3E0)

        // Shiyu v1 mutations (missing/unknown ratings, invalid dates, truncated payloads).
        let v1Fixture = try Fixture.data("HoYoLAB/hadal-info-v1.json")
        for broken in rng.truncated(v1Fixture) {
            let client = HoYoLABFixtures.client(StubServer { _ in .json(200, broken) })
            await #expect(throws: HoYoLABError.decodeError) { try await client.shiyuCycle(for: role) }
        }
        let v1Text = String(decoding: v1Fixture, as: UTF8.self)
        let badRatingV1 = v1Text.replacingOccurrences(of: #""rating": "A""#, with: #""rating": "Z""#)
        await #expect(throws: HoYoLABError.decodeError) {
            try await HoYoLABFixtures.client(StubServer { _ in .json(badRatingV1) }).shiyuCycle(for: role)
        }
        let nullV1 = #"{"retcode":0,"data":{"hadal_ver":"v1","hadal_info_v1":null,"hadal_info_v2":null}}"#
        #expect(try await HoYoLABFixtures.client(StubServer { _ in .json(nullV1) }).shiyuCycle(for: role) == nil)
        let nullV2 = #"{"retcode":0,"data":{"hadal_ver":"v2","hadal_info_v1":null,"hadal_info_v2":null}}"#
        #expect(try await HoYoLABFixtures.client(StubServer { _ in .json(nullV2) }).shiyuCycle(for: role) == nil)

        // Shiyu v2 single-object vs array buffs, array vs object monster_info, unknown affinities.
        let v2Adversarial = """
        {"retcode":0,"data":{
         "hadal_ver":"v2",
         "hadal_info_v2":{
          "zone_id":62099,
          "hadal_begin_time":{"year":2028,"month":2,"day":29,"hour":4,"minute":0,"second":0},
          "hadal_end_time":{"year":2028,"month":3,"day":14,"hour":3,"minute":59,"second":59},
          "brief":{"cur_period_zone_layer_count":4,"score":0,"rating":"","rank_percent":-5,"battle_time":0,"max_score":0},
          "fourth_layer_detail":{
           "rating":"",
           "buffer":{"title":"Single Buff","desc":"Text","icon":""},
           "buffs":[{"name":"","text":"","icon":""},{"title":"Single Buff","desc":"Text"}],
           "layer_challenge_info_list":[
            {"layer_id":1,"max_score":20000,"monster_info":[
             {"id":1,"name":"Boss","physics_weakness":1,"fire_weakness":-1,"ice_weakness":0,"elec_weakness":99,"ether_weakness":-99}
            ]}
           ]
          }
         }
        }}
        """
        let shiyu = try #require(try await HoYoLABFixtures.client(StubServer { _ in .json(v2Adversarial) }).shiyuCycle(for: role))
        #expect(shiyu.outcome == .reached(frontier: 4))
        #expect(shiyu.maxScore == nil && shiyu.topRankBasisPoints == nil && shiyu.clearSeconds == nil)
        #expect(shiyu.frontiers.count == 1)
        #expect(shiyu.frontiers[0].buffs.count == 1)
        #expect(shiyu.frontiers[0].preClearNodes.count == 1)
        #expect(shiyu.frontiers[0].preClearNodes[0].monsters[0].affinities == [
            .physical: .weakness, .fire: .resistance, .ice: .neutral,
        ])

        // AssaultCycle.Buff color tag stripping and Run non-HTTPS art candidate filtering.
        let longUnclosed = "<color=#FFFFFF" + String(repeating: "a", count: 4096)
        let buff = AssaultCycle.Buff(name: "Test",
                                     text: #"<color=#FF0000>ATK +20%</color>\n<COLOR=#00FF00>Crit</color> "# + longUnclosed,
                                     icon: nil)
        #expect(buff.text.contains("ATK +20%\nCrit "))
        #expect(!buff.text.contains("<color=#FF0000>") && !buff.text.contains("</color>"))

        let run = AssaultCycle.Run(
            boss: "Boss", stars: 3, score: 20_000,
            bossIcon: URL(string: "http://insecure.example/icon.png"),
            bossArt: URL(string: "https://cdn.example/art.png"),
            bossArtCandidates: [
                URL(string: "http://insecure.example/a.png")!,
                URL(string: "https://cdn.example/art.png")!,
                URL(string: "https://cdn.example/art.png")!, // duplicate stripped
                URL(string: "file:///tmp/local.png")!,
            ]
        )
        #expect(run.bossArtCandidates == [URL(string: "https://cdn.example/art.png")!])
        #expect(run.portraitURL == URL(string: "https://cdn.example/art.png"))

        // NotoriousHuntWeek Codable rejects out-of-range clears and clamps random confirm/undo walks.
        for badClears in [Int.min, -1, 4, 100, Int.max] {
            let json = Data(#"{"week":{"monday":"2026-12-07"},"clears":\#(badClears)}"#.utf8)
            #expect(throws: DecodingError.self) {
                _ = try JSONDecoder().decode(NotoriousHuntWeek.self, from: json)
            }
        }
        let clock = ServerRegion.america.clock
        var hunt = NotoriousHuntWeek.fresh(at: StoreFixtures.now, clock: clock)
        for _ in 0..<100 {
            let offset = Double(rng.index(21 * 86_400)) - 7 * 86_400
            let moment = StoreFixtures.now.addingTimeInterval(offset)
            hunt = rng.index(2) == 0 ? hunt.confirmingClear(at: moment, clock: clock)
                : hunt.undoingClear(at: moment, clock: clock)
            #expect((0...NotoriousHuntWeek.weeklyRewardedClears).contains(hunt.clears))
            #expect(hunt.week == clock.week(containing: moment))
        }
    }
}
