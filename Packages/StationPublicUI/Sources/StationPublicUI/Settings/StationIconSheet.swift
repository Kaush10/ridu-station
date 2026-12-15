#if os(iOS)
import StationDesignKit
import SwiftUI
import UIKit

struct StationIconSheet: View {
    @State var preview: StationIcon
    @Binding var active: String?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dismiss) private var dismiss
    @State private var dark = false
    @State private var applying = false
    @State private var failed = false
    private let icons = StationIcon.collection
    private let store = StationIconStore.shared
    private var selected: Bool { preview.alternateName == active }
    private var locked: Bool { preview.alternateName != nil && !store.owned }

    var body: some View {
        StationDrawer(.workspace, layout: .scrollFilling, spacing: 16, dismissDisabled: applying) {
            hero
            VStack(alignment: .leading, spacing: 4) {
                Text(preview.name)
                    .publicText(PublicTextStyle(32, .bold, tracking: -0.035))
                    .accessibilityAddTraits(.isHeader)
                Text(detail)
                    .publicText(PublicTextStyle(15, color: PublicColor.detail))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("public.icons.detail")
            }
            .padding(.horizontal, 4)
            tray
        } footer: {
            controls
        }
        .task { await store.load() }
        .sensoryFeedback(PublicHaptics.success, trigger: store.status) { _, status in
            status == .unlocked || status == .restored
        }
        .sensoryFeedback(PublicHaptics.failure, trigger: failed) { _, failure in failure }
        .accessibilityIdentifier("public.icons")
    }

    private var hero: some View {
        ZStack {
            RadialGradient(colors: [Color(rgba: dark ? preview.dark : preview.light).opacity(0.45), .clear],
                           center: .center, startRadius: 62, endRadius: 200)
                .frame(height: 268)
                .accessibilityHidden(true)
            StationIconArt(icon: preview, side: 268, dark: dark)
                .id(preview.id)
                .transition(reduced ? .opacity : .scale(scale: 0.88).combined(with: .opacity))
        }
        .animation(reduced ? PublicMotion.light : PublicMotion.passLatch, value: preview.id)
        .animation(PublicMotion.light, value: dark)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            Button {
                dark.toggle()
            } label: {
                Image(systemName: "circle.lefthalf.filled")
                    .fixedPublicFont(.symbol(20, .medium))
                    .rotationEffect(.degrees(dark ? 180 : 0))
                    .animation(reduced ? nil : PublicMotion.deckMorph, value: dark)
                    .frame(width: PublicMetric.tap, height: PublicMetric.tap)
                    .publicSurface(.drawerPill())
                    .publicChromeSink()
            }
            .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
            .accessibilityLabel("Preview appearance")
            .accessibilityValue(dark ? "Dark" : "Light")
            .accessibilityIdentifier("public.icons.appearance")
        }
    }

    private var tray: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHGrid(rows: Array(repeating: GridItem(.fixed(60), spacing: 18), count: 2), spacing: 15) {
                    ForEach(icons) { icon in
                        let current = active == icon.alternateName
                        let picked = preview == icon
                        Button {
                            failed = false
                            preview = icon
                        } label: {
                            StationIconArt(icon: icon, side: 60, dark: dark)
                                .overlay {
                                    RoundedRectangle(cornerRadius: PublicRadius.tile, style: .continuous)
                                        .stroke(PublicColor.text, lineWidth: 2)
                                        .padding(-4)
                                        .opacity(picked ? 1 : 0)
                                }
                                .overlay(alignment: .bottom) {
                                    if current {
                                        AccountLamp(lamp: .green, size: 7)
                                            .offset(y: 12)
                                    }
                                }
                                .publicChromeSink()
                        }
                        .id(icon.id)
                        .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
                        .accessibilityLabel(icon.name)
                        .accessibilityValue(current ? "On Home Screen" : "")
                        .accessibilityAddTraits(picked ? .isSelected : [])
                        .accessibilityIdentifier("public.icons.\(icon.id)")
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 16)
                .padding(.top, 15)
                .padding(.bottom, 19)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .publicSurface(.well(radius: PublicRadius.slab))
            .clipShape(RoundedRectangle(cornerRadius: PublicRadius.slab, style: .continuous))
            .onAppear { proxy.scrollTo(preview.id, anchor: .center) }
        }
        .disabled(applying)
    }

    private var detail: String {
        if failed { return "iOS couldn’t change the icon. Your current icon is still in place." }
        if selected && store.owned { return "On your Home Screen" }
        switch store.status {
        case .pending: return "Waiting for purchase approval."
        case .unverified: return "Couldn’t verify the purchase. Try Restore Purchase."
        case .failed: return "Couldn’t reach the App Store. Try again."
        case .nothingToRestore: return "No icon purchase found on this Apple Account."
        case .restored: return "Purchase restored. Choose an icon to use."
        case .unlocked: return "All icons unlocked. Choose one to use."
        case .revoked: return "Your purchase is no longer active. Wake is free."
        case .unavailable where locked: return "Price unavailable. You can still preview every icon."
        default:
            if selected { return "On your Home Screen" }
            if locked { return "One purchase for every alternate icon." }
            return preview.alternateName == nil ? "Free default icon" : "Included in your collection"
        }
    }

    private var controls: some View {
        VStack(spacing: 3) {
            if applying || (store.busy && locked) {
                Text(applying ? "Changing icon" : "Checking App Store").publicKeyReadout(.working)
            } else if selected {
                Button("Done") { dismiss() }.buttonStyle(.publicKey(.metal, fillsWidth: true))
            } else if !locked {
                Button("Use \(preview.name)") { apply(preview) }
                    .buttonStyle(.publicKey(.lit, fillsWidth: true))
                    .accessibilityIdentifier("public.icons.apply")
            } else if store.status == .pending {
                Text("Awaiting approval").publicKeyReadout(.confirmed)
            } else if let price = store.displayPrice {
                Button("Unlock \(icons.count - 1) icons · \(price)") { Task { await store.purchase() } }
                    .buttonStyle(.publicKey(.lit, fillsWidth: true))
                    .accessibilityIdentifier("public.icons.unlock")
            } else {
                Button("Try Again") { Task { await store.load() } }
                    .buttonStyle(.publicKey(.metal, fillsWidth: true))
            }
            if !store.owned {
                Button("Restore Purchase") { Task { await store.restore() } }
                    .buttonStyle(.plain)
                    .publicText(PublicTextStyle(15, .medium, color: PublicColor.detail))
                    .frame(minHeight: PublicMetric.tap)
                    .disabled(store.busy || applying)
                    .accessibilityIdentifier("public.icons.restore")
            }
        }
        .padding(.horizontal, PublicMetric.gutter)
        .padding(.vertical, 8)
    }

    private func apply(_ icon: StationIcon) {
        guard !applying, icon.alternateName == nil || store.owned else { return }
        applying = true
        failed = false
        Task {
            defer { applying = false }
            do {
                try await UIApplication.shared.setAlternateIconName(icon.alternateName)
                active = UIApplication.shared.alternateIconName
                failed = active != icon.alternateName
            } catch {
                failed = true
            }
        }
    }
}
#endif
