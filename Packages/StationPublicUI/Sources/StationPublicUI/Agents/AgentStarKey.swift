import StationCore
import StationDesignKit
import SwiftUI

struct AgentStarKey: View {
    let agent: AgentID
    let name: String
    let starred: Bool
    var compact = false
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Button {
            Task { await station.setStarred(!starred, agent: agent) }
        } label: {
            Image(systemName: "star")
                .foregroundStyle(starred ? PublicColor.amber : PublicColor.text)
                .overlay {
                    Image(systemName: "star.fill")
                        .foregroundStyle(PublicColor.amber)
                        .opacity(starred ? 1 : 0)
                        .scaleEffect(reduced || starred ? 1 : 0.45)
                }
                .fixedPublicFont(.symbol(compact ? 13 : 15, .semibold))
                .animation(reduced ? nil : PublicMotion.tabSnap, value: starred)
                .id(agent)
                .frame(width: 34, height: 34)
                .stationInteractiveGlass(in: Circle())
                .frame(width: PublicMetric.tap, height: PublicMetric.tap)
                .contentShape(.rect)
        }
        .buttonStyle(AgentsPressStyle(haptic: PublicHaptics.selection))
        .accessibilityLabel(starred ? "Unstar \(name)" : "Star \(name)")
    }
}
