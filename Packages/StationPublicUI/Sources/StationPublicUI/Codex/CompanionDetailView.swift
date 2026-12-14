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
    @State private var read = CodexRead()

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
                                offline: offline) { read.retry() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .readDetail($detail, read: $read, resource: subject, offline: station.inputs.isOffline) { await load() }
    }
}

extension View {
    /// A page change discards the previous subject. Reconnecting keeps the current one readable.
    func readDetail<Value: Hashable & Sendable, Resource: Equatable>(
        _ detail: Binding<CompanionDetail<Value>>, read: Binding<CodexRead>, resource: Resource, offline: Bool,
        load: @escaping @MainActor () async -> CompanionDetail<Value>
    ) -> some View {
        onChange(of: resource) { detail.wrappedValue = .loading }
            .codexRead(read, resource: resource, offline: offline) {
                let request = read.wrappedValue.request
                if detail.wrappedValue.value == nil { detail.wrappedValue = .loading }
                let result = await load()
                guard !Task.isCancelled, request == read.wrappedValue.request else { return false }
                if case .unavailable = result, detail.wrappedValue.value != nil { return true }
                withAnimation(PublicMotion.headFade) { detail.wrappedValue = result }
                if case .unavailable = result { return false }
                return true
            }
    }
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
