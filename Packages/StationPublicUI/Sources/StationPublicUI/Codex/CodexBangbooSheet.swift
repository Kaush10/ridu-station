import StationCore
import StationDesignKit
import SwiftUI

struct CodexBangbooSheet: View {
    let name: String
    @Environment(PublicStation.self) private var station

    var body: some View {
        let inputs = station.inputs
        let key = CodexKey.normalize(name)
        let catalog = inputs.catalog.bangboos.first { CodexKey.normalize($0.name) == key }
        let owned = (inputs.roster?.bangboos?.value ?? []).first {
            if let catalogID = catalog?.id, $0.id == catalogID { return true }
            return CodexKey.normalize($0.name) == key
        }
        let offlineSavedAt: Date? = (inputs.isOffline || inputs.companion.isOffline)
            ? inputs.companion.currentAssaultBrief?.savedAt : nil

        StationDrawer(.heroPeek) {
            if let savedAt = offlineSavedAt {
                StationOfflinePill(savedText: CodexFormat.savedTime(savedAt, timeZone: inputs.region.timeZone))
            }
            HStack(spacing: 14) {
                ZStack(alignment: .bottom) {
                    AgentsPortrait(name: catalog?.name ?? name,
                                   art: inputs.remoteArt ? catalog?.portrait : nil,
                                   attribute: catalog?.attribute,
                                   radius: 18, depth: .card, monogram: 28)
                    if let rarity = AgentsStyle.rarity(catalog?.rarity ?? owned?.rarity) {
                        RarityLine(rarity)
                    }
                }
                .frame(width: 72, height: 72)
                .clipShape(.rect(cornerRadius: 18))

                VStack(alignment: .leading, spacing: 6) {
                    Text(catalog?.name ?? name).publicText(CodexStyle.sectionTitle)
                    PublicFlowLayout(spacing: 6, lineSpacing: 6) {
                        if let rarity = catalog?.rarity ?? owned?.rarity {
                            CodexBadgeChip(label: "\(rarity.rawValue)-Rank",
                                           color: rarity == .s ? PublicColor.rankS : PublicColor.rankA)
                        }
                        if let attribute = catalog?.attribute {
                            CodexAttributePill(attribute: attribute, role: .neutral)
                        }
                        if let faction = catalog?.faction {
                            CodexBadgeChip(label: faction)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .publicSurface(.slab())
            .stationHero()

            VStack(alignment: .leading, spacing: 6) {
                Text("ROSTER STATUS").publicText(CodexStyle.kicker)
                if let owned {
                    HStack(spacing: 10) {
                        PublicFigure("Lv \(owned.level)", style: CodexStyle.statFigure)
                        Text("Rank \(owned.rank)").publicText(CodexStyle.detail)
                    }
                } else {
                    Text("Not in your synced Bangboo roster.").publicText(CodexStyle.detail)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .publicSurface(.slab())
        }
    }
}
