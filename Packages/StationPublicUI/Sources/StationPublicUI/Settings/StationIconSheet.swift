#if os(iOS)
import StationDesignKit
import SwiftUI
import UIKit

struct StationIconSheet: View {
    @State var preview: StationIcon
    @Binding var active: String?
    var store = StationIconStore.shared
    @State var stage = Stage.browse
    @State var notice: Notice? = nil
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage("station.icons.awaitingProduct") private var awaiting: StationIconRequest?
    @AppStorage("station.icons.refundsShown") private var refundsShown = ""
    @State private var dark = false
    @State private var requestType: StationIconStore.Operation?
    @State private var visibleOperation: StationIconStore.Operation?
    private var operation: StationIconStore.Operation? { requestType ?? store.operation }
    private var asking: Bool { requestType != nil }
    @State private var installAsked = false
    /// A sheet reopened during a change waits for it too.
    private var applying: Bool { installAsked || store.installing }
    @State private var inspecting = false
    @State private var retry: StationIconOffer?
    @State private var returnStage = Stage.packs
    @State private var won: Set<StationIconPack>?
    private let icons = StationIcon.collection

    enum Stage: Hashable {
        case packs, browse, supporter, recovery(StationIconRecovery), unlocked(String)
    }

    enum Notice { case changeFailed, refunded, notApproved }

    private var wake: StationIcon { icons.first ?? preview }
    private var current: StationIcon { icons.first { $0.alternateName == active } ?? wake }
    private var locked: Bool { !store.canInstall(preview) }
    private var buying: Bool { operation == .purchase }
    private var allOwned: Bool { store.unlockedPacks.count == StationIconPack.allCases.count }
    private var winnings: [StationIcon] {
        let packs = won ?? store.unlockedPacks
        if packs.count == 1, let pack = packs.first { return pack.icons }
        return icons.filter { $0.pack.map(packs.contains) ?? false }
    }
    private var packIcons: [StationIcon] { preview.pack?.icons ?? [wake] }

    var body: some View {
        StationDrawer(.workspace, layout: .plain, dismissDisabled: installAsked || asking) {
            page
        } footer: {
            controls
                .padding(.horizontal, 20)
                .padding(.top, 12)
        }
        .accessibilityHidden(inspecting)
        .fullScreenCover(isPresented: $inspecting) {
            StationIconInspector(preview: Binding(get: { preview }, set: { pick($0) }), dark: $dark)
        }
        .task {
            guard !store.devicePreview else { return }
            if !allOwned, store.displayPrice(for: .supporter) == nil { await store.load() }
            followAccess()
        }
        .task(id: operation) {
            visibleOperation = nil
            guard let operation else { return }
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            visibleOperation = operation
        }
        .onChange(of: store.refundedPacks) { _, _ in followAccess() }
        .onChange(of: store.unlockedPacks) { _, _ in followAccess() }
        .onChange(of: store.status) { _, status in
            if status == .revoked || status == .unlocked { followAccess() }
        }
        .onChange(of: store.installing) { active = store.installedIcon }
        .onChange(of: store.resetCount) { active = store.installedIcon }
        .onChange(of: stage) { UIAccessibility.post(notification: .screenChanged, argument: nil) }
        .sensoryFeedback(trigger: stage) { _, stage in
            switch stage {
            case .unlocked: PublicHaptics.success
            case .recovery(.pending), .recovery(.noNewPacks): nil
            case .recovery: PublicHaptics.warning
            default: nil
            }
        }
        .sensoryFeedback(trigger: notice) { _, notice in notice == .changeFailed ? PublicHaptics.failure : nil }
        .sensoryFeedback(PublicHaptics.detent, trigger: active)
        .accessibilityIdentifier("public.icons")
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                switch stage {
                case .packs:
                    StationIconPacks(store: store, current: current, dark: dark, open: open)
                case .browse:
                    back("Icon packs", to: .packs)
                    hero
                    StationIconHeading(title: title, detail: detail)
                    if preview.pack != nil { tray.padding(.top, 18) }
                case .supporter:
                    back(returnStage == .browse ? preview.pack?.title ?? "Icon packs" : "Icon packs", to: returnStage)
                    StationSupporter(dark: dark, owned: store.unlockedPacks.count)
                case .recovery(let state):
                    StationIconRecoveryView(state: state, detail: notice == .notApproved ? notApproved : state.detail)
                        .overlay(alignment: .topLeading) {
                            if [.pending, .purchaseFailed, .unverified].contains(state) { back("Icon packs", to: .packs) }
                        }
                case .unlocked(let title):
                    StationIconUnlocked(icons: winnings, title: title, current: current, dark: dark, preview: $preview)
                }
            }
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.top, StationIconHeading.drawerTop)
            .padding(.bottom, 18)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .id(stage)
        .transition(.opacity)
        .background { PublicColor.artGround.ignoresSafeArea() }
        .disabled(asking || applying)
    }

    private func back(_ title: String, to destination: Stage) -> some View {
        Button { go(destination) } label: {
            Label(title, systemImage: "chevron.left")
                .publicText(PublicTextStyle(16, .medium, color: PublicColor.figureDim))
                .frame(minHeight: PublicMetric.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
        .accessibilityIdentifier("public.icons.back")
    }

    private var hero: some View {
        let side: CGFloat = 280
        // The StoreKit sheet covers the lower half, so the icon shrinks to stay above it.
        let shown: CGFloat = buying && !reduced ? 222 : side
        let tint = Color(rgba: dark ? preview.dark : preview.light)
        return Button(action: { inspecting = true }) {
            ZStack {
                StationIconArt(icon: preview, side: side, dark: dark)
                    .overlay(alignment: .top) {
                        StationIconEdge(side: side, color: tint.mix(with: PublicColor.black, by: 0.62))
                    }
                    .id(preview.id)
                    .transition(reduced ? .opacity : .scale(scale: 0.88).combined(with: .opacity))
            }
            .publicChromeSink()
        }
        .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.glassKey))
        .accessibilityLabel("\(preview.name) icon")
        .accessibilityHint("Opens the full-screen preview")
        .accessibilityIdentifier("public.icons.inspect")
        .scaleEffect(shown / side, anchor: .top)
        .frame(height: shown, alignment: .top)
        .animation(reduced ? PublicMotion.light : PublicMotion.passLatch, value: preview.id)
        .frame(maxWidth: .infinity)
        .padding(.top, 18)
        .padding(.bottom, 36)
        .background(alignment: .top) {
            EllipticalGradient(stops: [
                .init(color: tint.opacity(0.35), location: 0),
                .init(color: tint.opacity(0.12), location: 0.48),
                .init(color: tint.opacity(0), location: 1),
            ], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.56)
                .frame(height: 400)
                .padding(.horizontal, -PublicMetric.gutter)
                .offset(y: -StationIconHeading.drawerTop)
                .animation(PublicMotion.reveal, value: tint)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .topTrailing) {
            Button(action: { inspecting = true }) {
                Image(systemName: "circle.lefthalf.filled")
                    .fixedPublicFont(.symbol(20, .medium))
                    .rotationEffect(.degrees(dark ? 180 : 0))
                    .frame(width: PublicMetric.tap, height: PublicMetric.tap)
                    .publicSurface(.drawerPill())
                    .publicChromeSink()
            }
            .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
            .accessibilityLabel("Compare Light and Dark")
            .accessibilityValue(dark ? "Dark" : "Light")
            .accessibilityIdentifier("public.icons.appearance")
            .offset(x: -3, y: -44)
        }
        .animation(reduced ? nil : PublicMotion.deckMorph, value: buying)
        .disabled(applying || buying)
    }

    private var tray: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(packIcons) { icon in
                        StationIconTile(icon: icon, side: 56, dark: dark, picked: preview == icon,
                                        current: current == icon) { pick(icon) }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 18)
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(.center, for: .alignment)
            .publicSurface(.well(radius: PublicRadius.slab))
            .clipShape(.rect(cornerRadius: PublicRadius.slab))
            .onAppear { proxy.scrollTo(preview.id, anchor: .center) }
            .onChange(of: preview.id) { _, id in
                withAnimation(reduced ? nil : PublicMotion.deckMorph) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private var title: String {
        switch notice {
        case .changeFailed: "Icon didn’t change"
        case .refunded: "Purchase refunded"
        case .notApproved, nil: preview.name
        }
    }

    private let notApproved = "No approval yet. If it was declined, restore purchases to ask again."

    private var detail: String {
        if notice == .changeFailed { return "\(current.name) is still on your Home Screen." }
        if notice == .refunded { return "You can still use Wake and any packs you own." }
        guard let pack = preview.pack else { return "The original. Always free." }
        let access = store.devicePreview ? "Local preview" : locked ? "One-time purchase" : "Owned"
        return "\(pack.title) · \(packIcons.count) icons · \(access)"
    }

    private struct Key {
        let title: String
        let id: String
        var phase = PublicKeyPhase.ready
        let action: () -> Void

        init(_ title: String, _ id: String, phase: PublicKeyPhase = .ready, action: @escaping () -> Void = {}) {
            self.title = title
            self.id = id
            self.phase = phase
            self.action = action
        }
    }

    @ViewBuilder private var controls: some View {
        if store.devicePreview && stage == .packs {
            LitKey("Done", fillsWidth: true) { dismiss() }
        } else {
            storeControls
        }
    }

    private var storeControls: some View {
        let key = primary
        return VStack(spacing: 4) {
            Button(key.title, action: key.action)
                .buttonStyle(PublicKeyStyle(kind: .lit, height: 55, label: PublicTextStyle(17, .bold), phase: key.phase))
                .disabled(key.phase != .ready || applying || asking || store.busy)
                .accessibilityIdentifier("public.icons.\(key.id)")
            secondary.frame(height: PublicMetric.tap)
                .disabled(applying || asking || store.busy)
        }
    }

    private var primary: Key {
        if applying { return Key("Changing icon", "working", phase: .working) }
        if let operation {
            guard visibleOperation == operation else {
                return Key(restingKey.title, "working", phase: .working)
            }
            switch operation {
            case .purchase: return Key("Waiting for the App Store", "working", phase: .working)
            case .restore: return Key("Restoring purchases", "working", phase: .working)
            case .load: return Key("Checking the App Store", "working", phase: .working)
            }
        }
        return restingKey
    }

    private var restingKey: Key {
        switch stage {
        case .packs:
            if allOwned { return Key("All packs unlocked", "owned", phase: .confirmed) }
            if store.pendingOffer != nil { return pendingKey }
            let price = store.displayPrice(for: .supporter).map { " · " + $0 } ?? ""
            return Key("Explore Supporter" + price, "supporter", action: showSupporter)
        case .supporter:
            if allOwned { return Key("All packs unlocked", "owned", phase: .confirmed) }
            return offerKey(.supporter)
        case .browse:
            if notice == .refunded { return browseKey }
            if notice == .changeFailed { return Key("Try Again", "retry", action: apply) }
            if preview == current { return Key("On your Home Screen", "applied", phase: .confirmed) }
            if locked, let pack = preview.pack { return offerKey(.pack(pack)) }
            return applyKey
        case .unlocked: return preview == current || locked ? browseKey : applyKey
        case .recovery(.pending): return Key("Check Approval", "check", action: check)
        case .recovery(.unverified), .recovery(.unavailable): return Key("Check Again", "check", action: check)
        case .recovery(.purchaseFailed):
            guard let retry = retry ?? preview.pack.map(StationIconOffer.pack) else { return browseKey }
            return offerKey(retry)
        case .recovery(.restoreFailed): return Key("Try Again", "retry", action: restore)
        case .recovery(.nothingToRestore), .recovery(.noNewPacks), .recovery(.purchasesOff): return browseKey
        }
    }

    private var applyKey: Key { Key("Use \(preview.name)", "apply", action: apply) }
    private var browseKey: Key { Key("Browse Packs", "browse") { go(.packs) } }
    private var pendingKey: Key { Key("Waiting for Approval", "pending") { go(.recovery(.pending)) } }

    private func offerKey(_ offer: StationIconOffer) -> Key {
        if store.pendingOffer != nil { return pendingKey }
        if store.status == .unverified { return Key("Check Purchase", "check", action: check) }
        if !store.canMakePayments { return Key("Purchases Off", "purchasesOff") { go(.recovery(.purchasesOff)) } }
        guard let price = store.displayPrice(for: offer) else { return Key("Try Again", "retry", action: check) }
        let label: String
        switch offer {
        case .pack(let pack): label = "Unlock \(pack.title)"
        case .supporter: label = "Become a Supporter"
        }
        return Key("\(label) · \(price)", "unlock") { buy(offer) }
    }

    @ViewBuilder private var secondary: some View {
        switch stage {
        case .recovery(.unverified), .recovery(.purchaseFailed), .recovery(.noNewPacks):
            link("Get Support", id: "support") { openURL(SettingsBoard.supportURL) }
        case .recovery(.pending), .recovery(.purchasesOff), .packs, .supporter:
            link("Restore Purchases", id: "restore", action: restore)
        case .recovery:
            link("Browse Packs", id: "browse") { go(.packs) }
        case .unlocked: link("Keep \(current.name)", id: "keep") { dismiss() }
        case .browse:
            if locked && !allOwned && store.pendingOffer == nil {
                link("All packs with Supporter", id: "supporter", action: showSupporter)
            } else if preview != wake && current != wake {
                link("Go Back to Wake", id: "wake") { open(wake) }
            } else {
                link("Browse Packs", id: "browse") { go(.packs) }
            }
        }
    }

    private func link(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .publicText(PublicTextStyle(16, color: PublicColor.figureDim))
                .lineLimit(1)
                .frame(minWidth: 200, minHeight: PublicMetric.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("public.icons.\(id)")
    }

    // MARK: Flow

    private func go(_ next: Stage) {
        guard stage != next else { return }
        notice = nil
        if next == .packs || next == .browse || next == .supporter { retry = nil }
        withAnimation(reduced ? PublicMotion.light : PublicMotion.headFade) { stage = next }
    }

    /// A notice describes the icon it was shown with, so choosing another one clears it.
    private func pick(_ icon: StationIcon) {
        preview = icon
        notice = nil
    }

    private func open(_ icon: StationIcon) {
        pick(icon)
        go(.browse)
    }

    private func showSupporter() {
        returnStage = stage
        go(.supporter)
    }

    private func buy(_ offer: StationIconOffer) {
        retry = offer
        ask(.purchase) { await store.purchase(offer) }
    }

    private func restore() {
        ask(.restore) { await store.restore() }
    }

    private func check() {
        ask(.load) { await store.load() }
    }

    private func ask(_ operation: StationIconStore.Operation, _ request: @escaping () async -> Void) {
        guard !asking, !store.busy else { return }
        requestType = operation
        let owned = store.unlockedPacks
        Task {
            await request()
            requestType = nil
            switch StationIconOutcome(of: operation, in: store, owned: owned) {
            case .unlocked(let packs): celebrate(packs)
            case .recovery(.pending):
                if operation == .purchase, let offer = store.pendingOffer {
                    awaiting = StationIconRequest(offer: offer, owned: owned)
                }
                let checked = operation == .load && stage == .recovery(.pending)
                go(.recovery(.pending))
                if checked { reportNoApproval() }
            case .recovery(let state): go(.recovery(state))
            case .unchanged:
                guard operation == .load else { return }
                let product = retry ?? (stage == .supporter ? .supporter : preview.pack.map(StationIconOffer.pack))
                if let product, store.displayPrice(for: product) == nil { go(.recovery(.unavailable)) }
                else if case .recovery = stage { go(.packs) }
            }
        }
    }

    private func reportNoApproval() {
        withAnimation(PublicMotion.light) { notice = .notApproved }
        UIAccessibility.post(notification: .announcement, argument: notApproved)
    }

    private func celebrate(_ packs: Set<StationIconPack>) {
        // Another pack can arrive while a request is still open. That request gets its own moment later.
        awaiting = store.pendingOffer.map { StationIconRequest(offer: $0, owned: store.unlockedPacks) }
        refundsShown = currentRefunds
        won = packs
        if !winnings.contains(preview), let first = winnings.first { preview = first }
        if packs.count == 1, let pack = packs.first { go(.unlocked("\(pack.title) unlocked")) }
        else { go(.unlocked("\(winnings.count) icons unlocked")) }
    }

    private var currentRefunds: String {
        store.refundedPacks.map(\.rawValue).sorted().joined(separator: ",")
    }

    private func followAccess() {
        guard !store.devicePreview, !asking, !installAsked else { return }
        if let packs = awaiting?.approvedPacks(in: store) {
            guard packs.isEmpty else {
                celebrate(packs)
                return
            }
            awaiting = nil
            if stage == .recovery(.pending) { go(.packs) }
        }
        let seen = Set(refundsShown.split(separator: ",").map(String.init))
        let newRefund = store.refundedPacks.contains { !seen.contains($0.rawValue) }
        if currentRefunds != refundsShown { refundsShown = currentRefunds }
        if newRefund {
            open(wake)
            notice = .refunded
        } else if case .unlocked = stage, locked {
            go(.packs)
        }
    }

    private func apply() {
        let icon = preview
        guard !applying, store.canInstall(icon) else { return }
        installAsked = true
        Task {
            await store.install(icon)
            active = store.installedIcon
            installAsked = false
            go(.browse)
            let revoked = icon.pack.map { store.refundedPacks.contains($0) } ?? false
            notice = active == icon.alternateName ? nil : (revoked ? .refunded : .changeFailed)
            // An approval or refund that arrived during the change waited, so this result kept its own icon.
            followAccess()
        }
    }
}

/// The icon's lower wall, 5 pt deep. It draws over the art's own contact shadow, which would bury it from behind.
private struct StationIconEdge: View {
    let side: CGFloat
    let color: Color

    var body: some View {
        Canvas { context, _ in
            let face = Path(roundedRect: CGRect(x: 0, y: 0, width: side, height: side),
                            cornerRadius: side * 0.225, style: .continuous)
            context.fill(face.offsetBy(dx: 0, dy: 5), with: .color(color))
            context.blendMode = .destinationOut
            context.fill(face, with: .color(PublicColor.black))
        }
        .frame(width: side, height: side + 5)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif
