#if DEBUG
import Foundation
import StationCore

extension PublicFixtureScene {
    var eventsCeremonyLink: PublicLink {
        switch self {
        case .eventsCodesSealed:
            PublicLink(root: .events, sheet: .codes, extras: ["ceremony": EventsCeremonyDebugStage.sealed.rawValue])
        case .eventsCodesStage2:
            PublicLink(root: .events, sheet: .codes, extras: ["ceremony": EventsCeremonyDebugStage.stage2First.rawValue])
        case .eventsCodesCooldown:
            PublicLink(root: .events, sheet: .codes, extras: ["ceremony": EventsCeremonyDebugStage.stage2Cooldown.rawValue])
        case .eventsCodesFinal:
            PublicLink(root: .events, sheet: .codes, extras: ["ceremony": EventsCeremonyDebugStage.stage2Final.rawValue])
        case .eventsCodesAlreadyUsed:
            PublicLink(root: .events, sheet: .codes, extras: ["ceremony": EventsCeremonyDebugStage.stage2Used.rawValue])
        case .eventsCodesAfterglow:
            PublicLink(root: .events, sheet: .codes, extras: ["ceremony": EventsCeremonyDebugStage.afterglow.rawValue])
        case .todayCheckInStamping:
            PublicLink(root: .today, extras: ["checkInStage": "stamping"])
        case .todayCheckInStamped:
            PublicLink(root: .today, extras: ["checkInStage": "stamped"])
        default:
            PublicLink(root: .events)
        }
    }

    func eventsCeremonySetup(_ setup: inout PublicFixture.Setup) {
        switch self {
        case .eventsCodesSealed, .eventsCodesStage2, .eventsCodesCooldown, .eventsCodesFinal,
             .eventsCodesAlreadyUsed, .eventsCodesAfterglow:
            setup.ceremonyCodes = true
            setup.pulls = PublicFixture.PullsSetup()
        case .todayCheckInStamping:
            setup.passActive = false
        case .todayCheckInStamped:
            setup.passActive = false
            setup.checkIn = "checkin-info-signed.json"
        default:
            break
        }
    }
}

extension PublicFixture {
    nonisolated static func ceremonyCodeEntries() -> [RedemptionCodeEntry] {
        let json = """
        [
          {"code":"FINALITY34","rewards":["Polychrome ×100","Senior Investigator Log ×2"],"firstSeen":"2026-12-02T07:00:00Z","expires":"2026-12-08T04:59:59Z","regions":["prod_gf_us","prod_gf_eu","prod_gf_jp","prod_gf_sg"],"source":"https://zenless-zone-zero.fandom.com/wiki/Redemption_Code"},
          {"code":"NEWERIDU34","rewards":["Polychrome ×100","Dennies ×30,000"],"firstSeen":"2026-12-02T07:00:00Z","expires":"2026-12-12T04:59:59Z","regions":["prod_gf_us","prod_gf_eu","prod_gf_jp","prod_gf_sg"],"source":"https://zenless-zone-zero.fandom.com/wiki/Redemption_Code"},
          {"code":"PROXYNET34","rewards":["Polychrome ×100","W-Engine Energy Module ×3"],"firstSeen":"2026-12-02T07:00:00Z","expires":"2026-12-12T04:59:59Z","regions":["prod_gf_us","prod_gf_eu","prod_gf_jp","prod_gf_sg"],"source":"https://zenless-zone-zero.fandom.com/wiki/Redemption_Code"},
          {"code":"STATION2DEC","rewards":["Polychrome ×60","Bangboo Algorithm Module ×2"],"firstSeen":"2026-12-01T15:00:00Z","expires":"2026-12-04T04:59:59Z","regions":["prod_gf_us","prod_gf_eu","prod_gf_jp","prod_gf_sg"],"source":"https://zenless-zone-zero.fandom.com/wiki/Redemption_Code"},
          {"code":"NOVEMBER23ZZ","rewards":["Polychrome ×50"],"firstSeen":"2026-11-23T15:00:00Z","expires":"2026-12-01T04:59:59Z","regions":["prod_gf_us","prod_gf_eu","prod_gf_jp","prod_gf_sg"],"source":"https://zenless-zone-zero.fandom.com/wiki/Redemption_Code"}
        ]
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([RedemptionCodeEntry].self, from: Data(json.utf8))) ?? []
    }

    nonisolated static func riduStrollReply() -> FixtureReply {
        let packs: [[String: Any]] = [
            [
                "id": "794",
                "title": "Zenless Zone Zero Ridu Stroll Sticker Pack 1",
                "url": "",
                "details": [
                    [
                        "id": "3294",
                        "url": "https://upload-os-bbs.hoyolab.com/upload/2024/03/18/857cec5220fba3911e7cc4f2d71cb704_432162002049094839.png",
                        "sort": 2,
                    ],
                    [
                        "id": "3306",
                        "url": "https://upload-os-bbs.hoyolab.com/upload/2024/03/18/c2f7223189562e417bb793bc4f9a14d5_776506363755025605.png",
                        "sort": 14,
                    ],
                ],
            ],
            [
                "id": "982",
                "title": "Zenless Zone Zero Ridu Stroll Sticker Pack 2",
                "url": "",
                "details": [
                    [
                        "id": "4983",
                        "url": "https://upload-os-bbs.hoyolab.com/upload/2024/07/26/66114e72aa9a408af394b630460ae857_291690210706161933.png",
                        "sort": 14,
                    ],
                ],
            ],
            [
                "id": "1035",
                "title": "Zenless Zone Zero Ridu Stroll Sticker Pack 3",
                "url": "",
                "details": [
                    [
                        "id": "5071",
                        "url": "https://upload-os-bbs.hoyolab.com/upload/2024/08/21/d298a7cca93f5fb4f94612103ff808eb_2446754917980972069.png",
                        "sort": 1,
                    ],
                    [
                        "id": "5072",
                        "url": "https://upload-os-bbs.hoyolab.com/upload/2024/08/21/7a66b0183866e7c64e31a4e142a68039_1163242628925833273.png",
                        "sort": 2,
                    ],
                ],
            ],
            [
                "id": "1965",
                "title": "Zenless Zone Zero Ridu Stroll Sticker Pack 5",
                "url": "",
                "details": [
                    [
                        "id": "8885",
                        "url": "https://upload-os-bbs.hoyolab.com/upload/2025/07/11/10818fdd0e5f08f71aa8c5dc681ea4a9_7048282157245824394.png",
                        "sort": 4,
                    ],
                    [
                        "id": "8891",
                        "url": "https://upload-os-bbs.hoyolab.com/upload/2025/07/11/5d5c12dbefafab301082b9bda798c96b_3967912478462863218.png",
                        "sort": 10,
                    ],
                    [
                        "id": "8893",
                        "url": "https://upload-os-bbs.hoyolab.com/upload/2025/07/11/2086256ae2fa27cfde3ea253bb614350_8025451422894618257.png",
                        "sort": 12,
                    ],
                    [
                        "id": "8896",
                        "url": "https://upload-os-bbs.hoyolab.com/upload/2025/07/11/9e2c94debb510451399cc44f63d1b105_5822292401242083005.png",
                        "sort": 15,
                    ],
                ],
            ],
        ]
        let wire: [String: Any] = [
            "retcode": 0,
            "message": "OK",
            "data": [
                "list": packs,
                "is_last": true,
                "last_id": "1965",
            ] as [String: Any],
        ]
        return .data((try? JSONSerialization.data(withJSONObject: wire)) ?? Data())
    }
}
#endif
