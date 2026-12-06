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
        StationDrawer(.heroPeek) {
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
                    if let owned {
                        Text("Owned · Lv \(owned.level) · Rank \(owned.rank)").publicText(CodexStyle.detail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .publicSurface(.slab())
            .stationHero()

            BangbooDepthDetails(name: catalog?.name ?? name)
        }
    }
}

struct BangbooDepthDetails: View {
    let name: String
    @Environment(PublicStation.self) private var station

    var body: some View {
        CompanionDetailView(subject: "Bangboo details", load: { await station.loadBangbooDepth(named: name) }) { board in
            CodexSkillSection(title: "Skills", rows: board.skills)
            if !board.stats.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Base stats").publicText(CodexStyle.sectionTitle).accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)
                        Text("Lv 60/60").publicText(CodexStyle.muted)
                    }
                    VStack(spacing: 8) {
                        ForEach(board.stats, id: \.stat) { stat in
                            HStack(alignment: .firstTextBaseline) {
                                Text(BuildFormat.mainName(stat.stat)).publicText(CodexStyle.detail)
                                Spacer(minLength: 8)
                                Text(stat.value.formatted(.number) + (stat.stat.isPercent ? "%" : ""))
                                    .publicText(CodexStyle.statSmall)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(PublicMetric.slabPadding)
                    .publicSurface(.drawerGroup(radius: PublicRadius.drawerGroup))
                }
            }
        }
        .id(name)
    }
}
