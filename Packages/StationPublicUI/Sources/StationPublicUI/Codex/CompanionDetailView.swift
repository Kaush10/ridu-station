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
                ProgressView {
                    Text("Loading \(subject)…").publicText(CodexStyle.detail)
                }
            case .ready(let value, let cachedAt):
                if defaultCacheLabel, let cachedAt {
                    let region = station.inputs.region
                    let day = EndgameFormat(region: region).day(cachedAt)
                    let time = CodexFormat.savedTime(cachedAt, timeZone: region.timeZone)
                    Text("Saved reference · \(day) · \(time)").publicText(CodexStyle.muted)
                }
                content(value, cachedAt)
            case .unavailable(let offline):
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        unavailable(offline: offline)
                        Spacer(minLength: 0)
                        retry
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        unavailable(offline: offline)
                        retry
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: attempt) {
            detail = .loading
            let result = await load()
            if !Task.isCancelled { detail = result }
        }
    }

    private func unavailable(offline: Bool) -> some View {
        let title = subject.prefix(1).uppercased() + subject.dropFirst()
        return Text(offline ? "Offline · no saved \(subject)" : "\(title) unavailable")
            .publicText(CodexStyle.detail)
    }

    private var retry: some View {
        Button("Retry") { attempt += 1 }
            .buttonStyle(.publicKey(.metal, compact: true))
            .accessibilityLabel("Retry loading \(subject)")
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
