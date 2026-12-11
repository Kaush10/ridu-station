import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct BangbooBoardTests {
    @Test func rankCellsInheritThePercentageFromTheWikiHeading() throws {
        let skill = try JSONDecoder().decode(BangbooSkill.self, from: Data("""
        {
          "name": "Personal Butler",
          "requirement": "When there's at least 2 Victoria Housekeeping Co. characters in your squad",
          "description": {
            "paragraphs": [{
              "spans": [
                {"text": "When there's at least 2 Victoria Housekeeping Co. characters in your squad: Active Skill generates an additional ", "style": "plain"},
                {"text": "X%", "style": "highlighted"},
                {"text": " Energy.", "style": "plain"}
              ]
            }]
          },
          "values": {
            "1": "Energy Generation Increase (%): 20",
            "2": "Energy Generation Increase (%): 25",
            "3": "Energy Generation Increase (%): 30",
            "4": "Energy Generation Increase (%): 35",
            "5": "Energy Generation Increase (%): 40"
          }
        }
        """.utf8))
        let row = BangbooSkillBoard(kind: "Additional ability", skill: skill)

        #expect(row.ranks == [1: "20%", 2: "25%", 3: "30%", 4: "35%", 5: "40%"])
        #expect(row.effect(rank: 1).text == "Active Skill generates an additional 20% Energy.")
        #expect(row.effect(rank: 5).text == "Active Skill generates an additional 40% Energy.")
    }
}
