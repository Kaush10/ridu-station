import CoreGraphics
import Foundation
import ImageIO
import StationCore
@testable import StationPublicUI

/// The cards exactly as the approved boards print them. Pictures are named by the board's own asset ids.
enum ShareCardSamples {
    static let owner = ShareCardOwner(nickname: "Belle", level: 60, uid: "100391824", server: "America")

    static func art(_ name: String) -> URL { URL(string: "https://art.test/\(name)")! }

    /// Reads a picture from a local folder by its name.
    static func loader(_ folder: String) -> ShareCardArtwork.Loader {
        { url, pixels in
            let file = URL(filePath: folder).appending(path: url.lastPathComponent)
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixels,
            ] as CFDictionary)
        }
    }

    static let yunkui = art("0FNVEXSETTB7C1E5J5CK1J5RE0.png")
    static let branch = art("7M1455EY6D3RDHRMCJVXG7BHK3.png")

    static func agent(graded: Bool = true) -> AgentShareCard {
        typealias Card = AgentShareCard
        func stat(_ name: String, _ value: String) -> Card.Stat { .init(name: name, value: value) }
        func line(_ name: String, _ value: String, _ upgrades: Int = 0, wasted: Bool = false) -> Card.Line {
            .init(name: name, value: value, upgrades: graded ? upgrades : nil, isUseful: !wasted)
        }
        func disc(_ main: Card.Stat, _ tier: BuildGrade.Tier, _ rolls: String, second: Bool = false, _ lines: [Card.Line]) -> Card.Disc {
            .init(setName: second ? "Branch & Blade" : "Yunkui Tales", level: "S  +15", art: second ? branch : yunkui, isSecondSet: second,
                  main: main, lines: lines, grade: graded ? .init(tier: tier, rolls: rolls) : nil)
        }
        return Card(
            owner: owner, name: "Yixuan", number: 1, level: 60, mindscape: 0, art: art("6RPQ7APX51F8VK1VD6GD61K4KF.png"),
            rarity: .s, rarityArt: art("60AE9DA31F9SRJGPXTBNABFNMS.png"),
            attribute: "Auric Ink", attributeArt: art("548C90J02ZQR2NRYVAM7WFFDMX.png"),
            specialty: "Rupture", specialtyArt: art("7F5BWTRRRY3M8DFCH16G5MC1CR.png"), coreUpgrades: 6, coreName: "F",
            skills: [.init(name: "Basic", level: "12", isCore: false), .init(name: "Dodge", level: "10", isCore: false),
                     .init(name: "Assist", level: "11", isCore: false), .init(name: "Special", level: "12", isCore: false),
                     .init(name: "Chain", level: "12", isCore: false), .init(name: "Core", level: "F", isCore: true)],
            leadStats: [stat("HP", "18,865"), stat("CRIT Rate", "53.0%"), stat("CRIT DMG", "171.6%")],
            supportStats: [stat("ATK", "1,714"), stat("DEF", "942"), stat("Ether DMG", "30.0%"), stat("Impact", "93"),
                           stat("PEN Ratio", "0%"), stat("Anomaly Prof.", "90")],
            target: "HP target   18,000", isTargetMet: true, grade: graded ? .init(tier: .god, rolls: "39.3 / 47.9") : nil,
            engine: .init(name: "Qingming Birdcage", detail: "Lv 60   ·   Refinement 2", isSignature: true,
                          art: art("5CSDN7242FKRAS94WJZ4WDE1HX.png")),
            sets: [.init(name: "Yunkui Tales", pieces: 4, art: yunkui), .init(name: "Branch & Blade", pieces: 2, art: branch)],
            discs: [
                disc(stat("HP", "2,200"), .god, "6.9 / 8.2",
                     [line("CRIT Rate", "7.2%", 2), line("CRIT DMG", "14.4%", 2), line("HP", "3.0%"), line("DEF", "15", wasted: true)]),
                disc(stat("ATK", "316"), .god, "6.7 / 8.2",
                     [line("CRIT Rate", "4.8%", 1), line("CRIT DMG", "14.4%", 2), line("HP", "6.0%", 1), line("PEN", "9", wasted: true)]),
                disc(stat("DEF", "184"), .zero, "8.1 / 8.2", second: true,
                     [line("CRIT Rate", "7.2%", 2), line("CRIT DMG", "14.4%", 2), line("HP", "6.0%", 1), line("ATK", "3.0%")]),
                disc(stat("CRIT DMG", "48.0%"), .god, "6.1 / 7.5",
                     [line("CRIT Rate", "9.6%", 3), line("HP", "6.0%", 1), line("ATK", "3.0%"), line("DEF", "15", wasted: true)]),
                disc(stat("Ether DMG", "30.0%"), .ss, "5.7 / 8.2", second: true,
                     [line("CRIT Rate", "4.8%", 1), line("CRIT DMG", "9.6%", 1), line("HP", "6.0%", 1), line("DEF", "30", 1, wasted: true)]),
                disc(stat("HP", "30.0%"), .sss, "5.9 / 7.6",
                     [line("CRIT Rate", "4.8%", 1), line("CRIT DMG", "14.4%", 2), line("ATK", "3.0%"), line("HP", "224", 1)]),
            ],
            provenance: graded ? "Enka showcase   ·   exact rolls" : "HoYoLAB   ·   ungraded"
        )
    }

    private static func team(_ agents: [String], _ bangboo: String) -> EndgameShareCardModel.Team {
        .init(agents: agents.map { .init(name: "Agent", art: art($0), rarity: .s) },
              bangboo: .init(name: "Bangboo", art: art(bangboo), rarity: .s))
    }

    static let teamA = team(["618HDKCD88HZN6KK73BSEK1DSJ.webp", "1H5T3M9ZDAAC00K9PZFKAY4TWR.webp", "7G9QVA7F3S68ZSH59YHCJ03PN7.png"],
                            "196V9Q11DJ3XYF2ZKV736XMSY4.webp")
    static let teamB = team(["6MHP3AER49099SRNDESX4D3TPV.webp", "7T8ZW2T7MV9JGQ5QVGCNV57H0S.webp", "78BX7EVZ03RBGN1HSPEPJ2PAG9.webp"],
                            "7QTJGRWWZGHQDAYK2S8V5GG19J.webp")
    static let teamC = team(["4FKB6NG0YYA765E0GNW15GDPFM.webp", "22HFE7V3KQX0WNM8VMPP3EY85H.webp", "6DDBKK9JDP2F8DAWMFVGRZWEWR.webp"],
                            "67E1EPXPRME4HDY22N4T9YRA9T.webp")

    static let assault = EndgameShareCardModel(owner: owner, dates: "NOV 21   —   DEC 05", result: .assault(.init(
        score: 68_420, stars: 9, maxStars: 9, top: "1.6%", stages: [
            .init(title: ["Corrupted", "Overlord Pompey"], art: art("4XR1SHWW84WX13AP1B2T4XS7RT.png"), artAnchor: 0.10,
                  buff: "Sneak Attack", buffArt: art("7JHZW4ANJKBJMRN9SGKQ70QN31.webp"), team: teamA, stars: 3, score: 24_860),
            .init(title: ["Dead End", "Butcher"], art: art("7N79QS9T9Y8DWBT0HQFJ8MCTR0.webp"), artAnchor: 0.46,
                  buff: "United Strength", buffArt: art("1GYQKE6S79V8KWGV9YBEY03MHZ.webp"), team: teamB, stars: 3, score: 21_340),
            .init(title: ["Typhon", "Destroyer"], art: art("6M4XF63863VAEJRFRPK7CBQCQN.png"), artAnchor: 0.15,
                  buff: "Heartcrusher", buffArt: art("7JHZW4ANJKBJMRN9SGKQ70QN31.webp"), team: teamC, stars: 3, score: 22_220),
        ])))

    static let shiyu: EndgameShareCardModel = {
        typealias Model = EndgameShareCardModel
        let teams = [(teamB, teamA), (teamA, teamC), (teamB, teamC), (teamC, teamA), (teamC, teamB), (teamA, teamB), (teamB, teamA)]
        let times = [(42, 50), (54, 64), (60, 67), (68, 77), (78, 96), (94, 117), (98, 124)]
        let nodes = zip(teams, times).enumerated().map { index, node in
            Model.Node(number: index + 1, isCleared: true, rating: index < 3 ? .sPlus : .s, sides: [
                .init(team: node.0.0, seconds: node.1.0), .init(team: node.0.1, seconds: node.1.1),
            ])
        }
        return Model(owner: owner, dates: "NOV 27   —   DEC 11",
                     result: .shiyu(.init(rating: .s, cleared: 7, seconds: 1089, nodes: nodes)))
    }()
}
