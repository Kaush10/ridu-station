#if os(iOS)
import StationDesignKit
import StoreKit
import SwiftUI
import UIKit

struct StationIconSheet: View {
    @State var preview: StationIcon
    @Binding var active: String?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    /// An Ask to Buy approval can arrive days later, so the wait outlives the sheet and the launch.
    @AppStorage("station.icons.awaitingApproval") private var awaiting = false
    @AppStorage("station.icons.refundShown") private var refundShown = false
    @State private var stage = Stage.browse
    @State private var notice: Notice?
    @State private var dark = false
    @State private var asking = false
    @State private var applying = false
    @State private var inspecting = false
    @State private var inspectedID: String?
    @State private var traySeeks = 0
    private let icons = StationIcon.collection
    private let store = StationIconStore.shared

    private enum Stage: Equatable {
        case browse, recovery(StationIconRecovery), unlocked(String)
    }

    private enum Notice { case changeFailed, refunded }

    private var wake: StationIcon { icons.first ?? preview }
    private var current: StationIcon { icons.first { $0.alternateName == active } ?? wake }
    private var locked: Bool { preview.alternateName != nil && !store.owned }
    private var buying: Bool { store.operation == .purchase }
    private var paid: Int { icons.count - 1 }

    var body: some View {
        StationDrawer(.workspace, layout: .scrollFilling, spacing: 0, dismissDisabled: applying || buying) {
            ZStack(alignment: .topLeading) {
                switch stage {
                case .browse:
                    browser.transition(.opacity)
                case .recovery(let state):
                    StationIconRecoveryView(state: state).transition(.opacity)
                case .unlocked(let title):
                    StationIconUnlocked(icons: icons, title: title, current: current, dark: dark, preview: $preview)
                        .transition(.opacity)
                }
            }
            .background {
                // The icon sheet is the board's flat black, past the drawer's insets and under its key bar.
                PublicColor.artGround
                    .padding(.horizontal, -PublicMetric.gutter)
                    .padding(.vertical, -1_200)
                    .accessibilityHidden(true)
            }
        } footer: {
            controls
                .disabled(applying || store.busy || asking)
                .padding(.horizontal, 20)
                .padding(.top, 14)
        }
        .accessibilityHidden(inspecting)
        .fullScreenCover(isPresented: $inspecting, onDismiss: finishInspecting) {
            StationIconInspector(preview: $preview, dark: $dark)
        }
        .task {
            if !store.owned, store.displayPrice == nil { await store.load() }
        }
        .onChange(of: store.status, initial: true) { _, status in follow(status) }
        .onChange(of: store.owned, initial: true) { _, owned in follow(owned: owned) }
        .onChange(of: store.resetCount) { active = UIApplication.shared.alternateIconName }
        .onChange(of: stage) { UIAccessibility.post(notification: .screenChanged, argument: nil) }
        .sensoryFeedback(trigger: stage) { _, stage in
            switch stage {
            case .unlocked: PublicHaptics.success
            case .recovery(.pending), .browse: nil
            case .recovery: PublicHaptics.warning
            }
        }
        .sensoryFeedback(trigger: notice) { _, notice in notice == .changeFailed ? PublicHaptics.failure : nil }
        .sensoryFeedback(PublicHaptics.detent, trigger: active)
        .accessibilityIdentifier("public.icons")
    }

    // MARK: Browse

    private var browser: some View {
        VStack(alignment: .leading, spacing: 0) {
            hero
            StationIconHeading(title: title, detail: detail)
            tray.padding(.top, 14)
        }
    }

    private var hero: some View {
        let side: CGFloat = 296
        // The StoreKit sheet covers the lower half, so the icon shrinks to stay above it.
        let shown: CGFloat = buying ? 240 : side
        let tint = Color(rgba: dark ? preview.dark : preview.light)
        return Button(action: inspect) {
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
        .padding(.top, buying ? 22 : 26)
        .padding(.bottom, buying ? 34 : 48)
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
            Button(action: inspect) {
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
            .offset(x: -3, y: -5)
        }
        .animation(reduced ? nil : PublicMotion.deckMorph, value: buying)
        .disabled(applying || buying)
    }

    private var tray: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHGrid(rows: Array(repeating: GridItem(.fixed(60), spacing: 20), count: 2), spacing: 15) {
                    ForEach(icons) { icon in
                        StationIconTile(icon: icon, side: 60, dark: dark, picked: preview == icon,
                                        current: current == icon) { pick(icon) }
                            .id(icon.id)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .publicSurface(.well(radius: PublicRadius.slab))
            .clipShape(RoundedRectangle(cornerRadius: PublicRadius.slab, style: .continuous))
            .onAppear { proxy.scrollTo(preview.id, anchor: .center) }
            .onChange(of: traySeeks) {
                withAnimation(reduced ? nil : PublicMotion.deckMorph) { proxy.scrollTo(preview.id, anchor: .center) }
            }
        }
        .disabled(applying || buying)
    }

    private var title: String {
        switch notice {
        case .changeFailed: "Icon didn’t change"
        case .refunded: "Purchase refunded"
        case nil: preview.name
        }
    }

    private var detail: String {
        if buying { return "Waiting for the App Store" }
        switch notice {
        case .changeFailed: return "\(current.name) is still on your Home Screen"
        case .refunded: return "\(current == wake ? "Back to Wake" : "Wake is free"). The other \(paid) are locked."
        case nil: break
        }
        if preview == wake { return "The original. Always free." }
        if !locked { return preview == current ? "In your collection" : "\(current.name) is on your Home Screen" }
        if store.status == .pending { return "Unlocks once the purchase is approved." }
        if !AppStore.canMakePayments { return "Purchases are off on this iPhone" }
        if store.displayPrice == nil, !store.busy {
            return "The price didn’t load. You can still look through every icon."
        }
        return "One purchase for every alternate icon."
    }

    // MARK: Keys

    private var controls: some View {
        VStack(spacing: 4) {
            if let working {
                Text(working).publicKeyReadout(.working, height: Self.keyHeight, label: Self.keyLabel)
                    .accessibilityIdentifier("public.icons.working")
            } else {
                primary
            }
            secondary
                .frame(height: PublicMetric.tap)
        }
    }

    private static let keyHeight: CGFloat = 52
    private static let keyLabel = PublicTextStyle(16, .bold)

    private var working: String? {
        if applying { return "Changing Icon" }
        switch store.operation {
        case .purchase: return "Waiting for the App Store"
        case .restore: return "Restoring"
        case .load: return stage != .browse || (locked && store.displayPrice == nil) ? "Checking App Store" : nil
        default: return nil
        }
    }

    @ViewBuilder private var primary: some View {
        switch stage {
        case .recovery(.nothingToRestore): unlockKey
        case .recovery(.pending): pendingKey
        case .recovery(.unverified): key("Check Again", id: "check", action: check)
        case .recovery(.purchaseFailed): key("Try Again", id: "retry", action: buy)
        case .recovery(.restoreFailed): key("Try Again", id: "retry", action: restore)
        case .recovery(.unavailable): key("Try Again", id: "retry", action: check)
        case .recovery(.purchasesOff): key("Browse Icons", id: "browse") { go(.browse) }
        case .unlocked where preview == current: key("Browse Icons", id: "browse") { go(.browse) }
        case .unlocked: applyKey
        case .browse:
            if notice == .refunded {
                unlockKey
            } else if notice == .changeFailed {
                key("Try Again", id: "retry") { apply(preview) }
            } else if preview == current {
                Text("On your Home Screen").publicKeyReadout(.confirmed, height: Self.keyHeight, label: Self.keyLabel)
                    .accessibilityIdentifier("public.icons.applied")
            } else if !locked {
                applyKey
            } else if store.status == .pending {
                pendingKey
            } else {
                unlockKey
            }
        }
    }

    private var applyKey: some View {
        key("Use \(preview.name)", id: "apply") { apply(preview) }
    }

    private var pendingKey: some View {
        key("Purchase Pending", id: "pending") {}.disabled(true)
    }

    @ViewBuilder private var unlockKey: some View {
        if !AppStore.canMakePayments {
            Color.clear.frame(height: Self.keyHeight)
        } else if let price = store.displayPrice {
            key("Unlock \(paid) icons · \(price)", id: "unlock", action: buy)
        } else {
            key("Try Again", id: "retry", action: check)
        }
    }

    private func key(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(PublicKeyStyle(kind: .lit, height: Self.keyHeight, label: Self.keyLabel))
            .accessibilityIdentifier("public.icons.\(id)")
    }

    @ViewBuilder private var secondary: some View {
        switch stage {
        case .recovery(.nothingToRestore): link("Restore Again", id: "restore", action: restore)
        case .recovery(.unverified), .recovery(.purchaseFailed):
            link("Get Support", id: "support") { openURL(SettingsBoard.supportURL) }
        case .recovery(.purchasesOff): link("Restore Purchase", id: "restore", action: restore)
        case .recovery: link("Browse Icons", id: "browse") { go(.browse) }
        case .unlocked: link("Keep \(current.name)", id: "keep") { dismiss() }
        case .browse:
            if notice == .changeFailed {
                link("Keep \(current.name)", id: "keep") { seek(current) }
            } else if !store.owned {
                link("Restore Purchase", id: "restore", action: restore)
            } else if preview != wake, current != wake {
                link("Go Back to Wake", id: "wake") { apply(wake) }
            } else {
                Color.clear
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
        withAnimation(reduced ? PublicMotion.headFade : PublicMotion.reveal) { stage = next }
    }

    private func pick(_ icon: StationIcon) {
        notice = nil
        preview = icon
    }

    private func seek(_ icon: StationIcon) {
        pick(icon)
        traySeeks += 1
    }

    private func inspect() {
        inspectedID = preview.id
        inspecting = true
    }

    private func finishInspecting() {
        if inspectedID != preview.id { seek(preview) }
    }

    private func buy() {
        notice = nil
        go(.browse)
        ask(failure: .purchaseFailed, title: "\(paid) new icons unlocked") { await store.purchase() }
    }

    // Cancelling the App Store sign-in leaves the screen as it was.
    private func restore() {
        ask(failure: .restoreFailed, idle: stage) { await store.restore() }
    }

    private func check() {
        ask(failure: .unavailable) { await store.load() }
    }

    private func ask(failure: StationIconRecovery, idle: Stage = .browse, title: String? = nil,
                     _ request: @escaping () async -> Void) {
        guard !asking, !store.busy else { return }
        asking = true
        Task {
            await request()
            asking = false
            if store.owned {
                celebrate(title)
                return
            }
            switch store.status {
            case .pending:
                awaiting = true
                go(.recovery(.pending))
            case .unverified: go(.recovery(.unverified))
            case .failed: go(.recovery(failure))
            case .nothingToRestore: go(.recovery(.nothingToRestore))
            case .unavailable: go(.recovery(AppStore.canMakePayments ? .unavailable : .purchasesOff))
            // A refunded account still reports its old transaction, so there is nothing left to restore.
            case .revoked where failure == .restoreFailed: go(.recovery(.nothingToRestore))
            case _ where failure == .unavailable && store.displayPrice == nil: go(.recovery(.unavailable))
            default: go(idle)
            }
        }
    }

    private func celebrate(_ title: String? = nil) {
        awaiting = false
        notice = nil
        go(.unlocked(title ?? "All \(icons.count) unlocked"))
    }

    private func follow(_ status: StationIconStore.Status) {
        switch status {
        // Signing in to another Apple Account also revokes access. Only a signed revocation is a refund.
        case .revoked where store.refunded && !refundShown && !asking:
            refundShown = true
            seek(wake)
            notice = .refunded
            go(.browse)
        case .unverified where !asking && !store.owned: go(.recovery(.unverified))
        case .idle where stage == .recovery(.pending) && !asking && !store.owned: go(.browse)
        default: break
        }
    }

    private func follow(owned: Bool) {
        if owned {
            refundShown = false
            if notice == .refunded { notice = nil }
            if awaiting, !asking { celebrate() }
        } else if case .unlocked = stage {
            go(.browse)
        }
    }

    private func apply(_ icon: StationIcon) {
        guard !applying, icon.alternateName == nil || store.owned else { return }
        if preview == icon { notice = nil } else { seek(icon) }
        applying = true
        Task {
            try? await UIApplication.shared.setAlternateIconName(icon.alternateName)
            // iOS is the only authority on what changed, so the lamp follows it and never the request.
            active = UIApplication.shared.alternateIconName
            applying = false
            notice = active == icon.alternateName ? nil : .changeFailed
            go(.browse)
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
