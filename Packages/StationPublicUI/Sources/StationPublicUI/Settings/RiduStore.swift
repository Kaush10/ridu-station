#if os(iOS)
import StationCore
import StationDesignKit
import SwiftUI

struct StoreFeedback: View {
    let store: StationIconStore

    private var message: (String, String)? {
        if store.busy { return ("Loading", "Checking purchases…") }
        return switch store.status {
        case .idle, .unlocked: nil
        case .failed, .unavailable: ("Cannot connect", "Offline · Access stays active")
        case .restored: ("Restored", store.craft.hasPass ? "Craft Pass is active" : "Purchases restored")
        case .nothingToRestore: ("Nothing to restore", "Check your Apple Account.")
        case .pending: ("Waiting for approval", "Check purchases later.")
        case .revoked: ("Purchase refunded", "Access updated")
        case .unverified: ("Couldn’t verify", "Check purchases before buying again.")
        }
    }

    var body: some View {
        if let message {
            SettingsWell {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(message.0).publicText(PublicType.rowTitle)
                        Text(message.1).publicText(PublicType.detail)
                    }
                    Spacer()
                    if store.busy { ProgressView() }
                    else if [.failed, .unavailable, .unverified].contains(store.status) {
                        Button("Retry") { Task { await store.load() } }.buttonStyle(PublicKeyStyle(.metal, compact: true))
                    } else if store.status == .restored { Image(systemName: "checkmark").foregroundStyle(PublicColor.lcdInk) }
                }.frame(minHeight: 55)
            }
        }
    }
}

struct RiduStore: View {
    @State var collection: StationCollection?
    var store = StationIconStore.shared
    @State private var hub = false
    @State private var icons = false
    @State private var agentID: AgentID?
    @State var skin = StoreCard.Skin.standard
    @Environment(PublicStation.self) private var station
    @State private var active = UIApplication.shared.alternateIconName
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var access: StationCraft { store.craft }
    private var partial: Bool { !access.collections.isEmpty && !access.hasPass }
    private var title: String {
        if collection != nil { return "Collections" }
        if access.hasPass { return "Craft Pass" }
        if access.remaining.isEmpty { return "Your collections" }
        return partial ? "Complete your pass" : "Ridu Store"
    }

    var body: some View {
        let build = collection == .skins ? StoreCard.build(station.inputs, agentID: agentID) : nil
        StationDrawer(.workspace, spacing: 16, dismissDisabled: store.operation == .purchase) {
            if collection != nil {
                HStack {
                    Button { collection = nil } label: { Image(systemName: "chevron.left").dial(16) }
                        .accessibilityLabel("Ridu Store")
                    CraftHeader(title: title, subtitle: subtitle)
                }
            } else { CraftHeader(title: title, subtitle: subtitle) }
            if let collection {
                CraftTabs(items: ["Icons", "Widgets", "Share Cards", "Watch"], index: Binding(get: {
                    StationCollection.allCases.firstIndex(of: collection) ?? 0
                }, set: { self.collection = StationCollection.allCases[$0] }))
                CollectionFitting(collection: collection, store: store, agentID: $agentID, skin: $skin, build: build)
            } else {
                CraftTicket(detail: access.hasPass ? "Active · Lifetime access" : "All four collections / Lifetime",
                            active: access.hasPass)
                if access.hasPass {
                    SettingsWell {
                        Button { self.collection = .icons } label: {
                            CraftRow(symbol: "square.grid.2x2", title: "All collections unlocked", detail: "Four collections · Lifetime") {
                                Image(systemName: "checkmark").foregroundStyle(PublicColor.lcdInk)
                            }
                        }.buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
                        Button { hub = true } label: {
                            CraftRow(symbol: "viewfinder", title: "Apply a widget frame", detail: "Open Widget Studio") {
                                Image(systemName: "chevron.right")
                            }
                        }
                    }
                } else {
                    Text(partial ? "YOUR COLLECTIONS" : "INCLUDED WITH CRAFT PASS").publicText(PublicType.kicker)
                    SettingsWell {
                        ForEach(StationCollection.allCases, id: \.self) { item in
                            Button { self.collection = item } label: { row(item) }
                                .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
                        }
                    }
                    HStack {
                        Text(partial ? "\(access.remaining.count) collections left" : "One payment").publicText(PublicType.rowTitle)
                        Spacer()
                        if let savings = store.savings { Text("Save \(savings)").dial(16, .bold, PublicColor.lcdInk) }
                    }
                    if partial, let total = store.remainingPrice {
                        Text("The remaining finishes cost " + total + " separately.").publicText(PublicType.detail)
                    } else {
                        Text("Includes future finishes. No subscription.").publicText(PublicType.detail)
                    }
                }
            }
            StoreFeedback(store: store)
        } footer: {
            VStack(spacing: 14) {
                if let collection {
                    if let build, store.shareSkinsUnlocked {
                        share(build, skin: skin, title: "Share " + skin.rawValue)
                            .buttonStyle(PublicKeyStyle(.lit, fillsWidth: true))
                    } else if access.collections.contains(collection) {
                        Button(collection == .icons ? "Choose App Icon" : collection == .frames ? "Open Widget Studio" : "Done") {
                            switch collection {
                            case .icons: icons = true
                            case .frames: hub = true
                            default: dismiss()
                            }
                        }.buttonStyle(PublicKeyStyle(.lit, fillsWidth: true))
                    } else {
                        purchase(.collection(collection), title: "Buy " + collection.rawValue)
                        if let build {
                            share(build, skin: .standard, title: freeOption(collection)).dial(15)
                        } else { Button(freeOption(collection)) { dismiss() }.dial(15) }
                    }
                } else if access.hasPass {
                    Button("Done") { dismiss() }.buttonStyle(PublicKeyStyle(.lit, fillsWidth: true))
                } else if let offer = store.bestOffer {
                    purchase(offer, title: offer == .upgrade ? "Upgrade to Craft Pass" : "Buy Craft Pass")
                }
                if collection == nil && !access.hasPass && !access.remaining.isEmpty {
                    Button(partial ? "Browse remaining collections" : "Browse individual collections") {
                        collection = access.remaining.first
                    }.dial(15)
                }
                if !access.hasPass {
                    Button("Restore Purchases") { Task { await store.restore() } }.dial(15)
                }
            }.padding(.horizontal, 20).padding(.bottom, 12).disabled(store.busy)
        }
        .scrollEdgeEffectHidden(true, for: .top)
        .buttonStyle(.plain)
        .task { if store.displayPrice(for: .pass) == nil { await store.load() } }
        .sheet(isPresented: $hub) { WidgetHub() }
        .sheet(isPresented: $icons) {
            if let first = StationIcon.collection.first { StationIconSheet(preview: first, active: $active, stage: .packs) }
        }
        .animation(reduced ? nil : PublicMotion.headFade, value: collection)
        .sensoryFeedback(PublicHaptics.selection, trigger: skin)
        .sensoryFeedback(trigger: access.collections) { before, after in after.count > before.count ? PublicHaptics.success : nil }
    }

    private func share(_ board: BuildBoard, skin: StoreCard.Skin, title: String) -> some View {
        ShareLink(item: StoreCard(board: board, skin: skin).export(using: store),
                  preview: SharePreview(board.agent.fullName)) { Text(title) }
    }

    private var subtitle: String {
        if collection != nil { return "Preview a finish with your data." }
        if access.hasPass { return "Purchase confirmed." }
        if access.remaining.isEmpty { return "All four collections unlocked." }
        if access.canUpgrade { return "Your icon purchase counts toward the pass." }
        return partial ? "Your collections are yours to keep." : "Original finishes, yours to keep."
    }

    private func freeOption(_ item: StationCollection) -> String {
        switch item {
        case .icons: "Keep Wake for free"
        case .skins: "Use Standard for free"
        case .frames: "Keep Full Bleed for free"
        case .finishes: "Keep Stock OLED for free"
        }
    }

    private func row(_ item: StationCollection) -> some View {
        let pair = switch item {
        case .icons: ("bolt.fill", "Eight sets of original icons")
        case .frames: ("rectangle.inset.filled", "Four hardware frame families")
        case .skins: ("doc.richtext", "New finishes for shared builds")
        case .finishes: ("applewatch", "Four in-app gauges")
        }
        return CraftRow(symbol: pair.0, title: item.rawValue, detail: pair.1, collection: item) {
            if access.collections.contains(item) {
                Label("Owned", systemImage: "checkmark").dial(13, .semibold, PublicColor.lcdInk)
            } else if partial || store.bestOffer == nil {
                Text(store.displayPrice(for: .collection(item)) ?? "—").dial(15)
            } else { Image(systemName: "checkmark").foregroundStyle(PublicColor.lcdInk) }
        }
    }

    private func purchase(_ offer: StationIconOffer, title: String) -> some View {
        let price = store.displayPrice(for: offer)
        return Button(title + (price.map { " · " + $0 } ?? "")) {
            Task { await store.purchase(offer) }
        }
        .buttonStyle(PublicKeyStyle(.lit, fillsWidth: true))
        .disabled(price == nil || !store.canMakePayments || store.pendingOffer != nil)
    }
}
#endif
