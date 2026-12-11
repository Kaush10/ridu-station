import StationCore
import StationDesignKit
import SwiftUI

struct CompanionDetailView<Value: Hashable & Sendable, Content: View>: View {
    let subject: String
    let load: () async -> CompanionDetail<Value>
    let content: (Value, Date?) -> Content
    private let defaultCacheLabel: Bool

    @Environment(PublicStation.self) private var station
    @State private var detail: CompanionDetail<Value> = .loading
    @State private var attempt = 0
    @State private var failures = 0

    init(subject: String, load: @escaping () async -> CompanionDetail<Value>, @ViewBuilder content: @escaping (Value) -> Content) {
        self.subject = subject
        self.load = load
        self.content = { value, _ in content(value) }
        defaultCacheLabel = true
    }

    init(subject: String, load: @escaping () async -> CompanionDetail<Value>,
         @ViewBuilder contentWithCache: @escaping (Value, Date?) -> Content) {
        self.subject = subject
        self.load = load
        content = contentWithCache
        defaultCacheLabel = false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PublicMetric.sectionGap) {
            switch detail {
            case .loading:
                CodexUnreadCard(heading: "FROM THE WIKI", subject: subject, loading: true, offline: false)
            case .ready(let value, let cachedAt):
                if defaultCacheLabel, let cachedAt {
                    let region = station.inputs.region
                    Text(CodexSheetStyle.savedReference(cachedAt, region: region)).publicText(CodexStyle.muted)
                }
                content(value, cachedAt)
            case .unavailable(let offline):
                CodexUnreadCard(heading: "FROM THE WIKI", subject: subject, loading: false,
                                offline: offline) { attempt += 1 }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(PublicHaptics.failure, trigger: failures)
        .task(id: CompanionReadKey(attempt: attempt, offline: station.inputs.isOffline)) {
            detail = .loading
            let result = await load()
            if !Task.isCancelled {
                withAnimation(PublicMotion.headFade) { detail = result }
                if attempt == 1, case .unavailable(offline: false) = result { failures += 1 }
            }
        }
    }

}

struct CompanionReadKey: Hashable {
    let attempt: Int
    let offline: Bool
}

extension CompanionDetail {
    var value: Value? {
        if case .ready(let value, _) = self { return value }
        return nil
    }
}

struct CodexSkillSection: View {
    let title: String
    let rows: [CodexSkillRow]

    var body: some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).publicText(CodexStyle.sectionTitle).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { EndgameHairline() }
                        DisclosureGroup {
                            StructuredMechanicVerbatim(mechanic: row.description)
                                .padding(.top, 8)
                                .padding(.bottom, 6)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(row.label).publicText(CodexStyle.muted)
                                Text(row.name).publicText(CodexStyle.cardTitle)
                            }
                            .frame(minHeight: PublicMetric.tap, alignment: .leading)
                        }
                        .tint(PublicColor.detail)
                        .padding(.vertical, 4)
                    }
                }
                .padding(.horizontal, PublicMetric.slabPadding)
                .publicSurface(.drawerGroup(radius: PublicRadius.drawerGroup))
            }
        }
    }
}
