#if os(iOS)
import StationDesignKit
import SwiftUI

public struct StationEntrance<Content: View>: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduced
    private let root: PublicRoot
    private let content: () -> Content

    public init(root: PublicRoot, @ViewBuilder content: @escaping () -> Content) {
        self.root = root
        self.content = content
    }

    public var body: some View {
        ZStack {
            PublicColor.chromeGraphiteLit.ignoresSafeArea()
            switch station.welcomeState {
            case .loading: EmptyView()
            case .welcome:
                FirstSignalView(root: root)
                    .transition(reduced ? .opacity : .asymmetric(
                        insertion: .opacity, removal: .scale(scale: 0.92, anchor: .top).combined(with: .opacity)))
                    .zIndex(1)
            case .admitted: content()
            }
        }
        .animation(reduced ? PublicMotion.headFade : PublicMotion.chamberFill, value: station.welcomeState == .welcome)
    }
}

struct FirstSignalView: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var page: PublicAccountPage?
    @Environment(PublicNavigation.self) private var navigation
    let root: PublicRoot?
    private var replay: Bool { root == nil }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 700
            VStack(spacing: 0) {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay {
                        FirstSignalFilm(covered: page != nil)
                    }
                    .clipped()
                BrushWordmark(.riduStation)
                    .padding(.top, compact ? 3 : 10)
                    .padding(.bottom, compact ? 16 : 25)
                Button("Sign in with HoYoLAB") { page = .signIn }
                    .buttonStyle(PublicKeyStyle(kind: .lit, height: 55, label: PublicTextStyle(17, .bold)))
                    .accessibilityIdentifier("welcome.signIn")
                    .padding(.horizontal, 24)
                alternatives
                    .padding(.top, compact ? 7 : 14)
                    .padding(.bottom, max(12, proxy.safeAreaInsets.bottom))
            }
            .ignoresSafeArea(.container, edges: .vertical)
        }
        .ignoresSafeArea(.keyboard)
        .background(PublicColor.chromeGraphiteLit.ignoresSafeArea())
        .onChange(of: root.flatMap { navigation.sheet(of: $0) }, initial: true) { _, route in
            guard let root, route?.accountPage != nil else { return }
            if let requested = navigation.takeWelcomePage(on: root) { page = requested }
        }
        #if DEBUG || TESTFLIGHT
        .overlay(alignment: .topTrailing) {
            if replay {
                Button("Close", systemImage: "xmark", role: .close) { dismiss() }
                    .labelStyle(.iconOnly)
                    .tint(PublicColor.text)
                    .frame(width: PublicMetric.tap, height: PublicMetric.tap)
                    .glassEffect()
                    .padding(.trailing, 16)
            }
        }
        #endif
        .sheet(item: $page) { page in
            #if DEBUG || TESTFLIGHT
            if replay {
                CeremonyLabAccountReplay(page: page)
            } else {
                PublicAccountPageView(page: page)
            }
            #else
            PublicAccountPageView(page: page)
            #endif
        }
    }

    private var alternatives: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 20))
        return layout {
            Button {
                page = .uid
            } label: {
                Text("Use UID")
                    .publicText(PublicTextStyle(15, .medium, maxScale: 1.35))
                    .frame(minWidth: PublicMetric.tap, minHeight: PublicMetric.tap)
                    .contentShape(Rectangle())
            }
            .accessibilityHint("Look up a public showcase.")
            .accessibilityIdentifier("welcome.uid")
            Button {
                if replay { dismiss() } else { station.continueAsGuest() }
            } label: {
                Text(replay || station.inputs.uid == nil ? "Continue as guest" : "Open saved Proxy")
                    .publicText(PublicTextStyle(15, color: PublicColor.detail, maxScale: 1.35))
                    .frame(minHeight: PublicMetric.tap)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("welcome.guest")
        }
        .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
    }
}
#endif
