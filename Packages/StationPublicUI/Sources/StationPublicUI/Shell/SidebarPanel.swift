import StationCore
import StationDesignKit
import SwiftUI

struct SidebarPanel<Header: View, Rows: View, Footer: View>: View {
    let sidebarIdentifier: String
    let header: Header
    let rows: Rows
    let footer: Footer

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.bottom, 23)
            ScrollView {
                rows
                    .padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)

            footer
                .padding(.horizontal, 30)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(sidebarIdentifier)
    }
}

public struct StationShellButtonStyle: ButtonStyle {
    private let prepare: () -> Void

    public init(prepare: @escaping () -> Void) {
        self.prepare = prepare
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : 1)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { prepare() }
            }
    }
}

public struct StationShellMenuButton: View {
    private let accessibilityIdentifier: String
    @Environment(\.stationShell) private var shell

    public init(accessibilityIdentifier: String = "sidebar.open") {
        self.accessibilityIdentifier = accessibilityIdentifier
    }

    public var body: some View {
        Button("Menu", systemImage: "sidebar.left") {
            shell.open()
        }
        .buttonStyle(StationShellButtonStyle(prepare: shell.prepareTap))
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

public struct StationShellSectionHeader: View {
    private let title: String

    public init(_ title: String) {
        self.title = title
    }

    public var body: some View {
        Text(title)
            .publicText(PublicType.kicker, color: PublicColor.faint)
            .textCase(.uppercase)
            .accessibilityAddTraits(.isHeader)
    }
}

public struct StationShellRow: View {
    private let title: String
    private let symbol: String
    private let fact: StationShellFact?
    private let isSelected: Bool
    private let accessibilityIdentifier: String?
    private let action: () -> Void
    @Environment(\.stationShell) private var shell

    public init(
        title: String,
        symbol: String,
        fact: StationShellFact? = nil,
        isSelected: Bool,
        accessibilityIdentifier: String? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.symbol = symbol
        self.fact = fact
        self.isSelected = isSelected
        self.accessibilityIdentifier = accessibilityIdentifier
        self.action = action
    }

    public var body: some View {
        let button = Button {
            shell.select(changed: !isSelected, action)
        } label: {
            HStack(spacing: 13) {
                Image(systemName: symbol)
                    .fixedPublicFont(.symbol(19))
                    .frame(width: 20)
                    .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 13) {
                        titleText
                        Spacer(minLength: 4)
                        factText
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        titleText
                        factText
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .foregroundStyle(PublicColor.text)
            .padding(.horizontal, 18)
            .padding(.vertical, 3)
            .frame(minHeight: PublicMetric.tap)
            .background(isSelected ? PublicColor.sidebarSelection : .clear,
                        in: RoundedRectangle(cornerRadius: PublicRadius.sidebarRow))
            .contentShape(Rectangle())
        }
        .buttonStyle(StationShellButtonStyle(prepare: isSelected ? {} : shell.prepareSelection))
        .accessibilityAddTraits(isSelected ? .isSelected : [])

        if let accessibilityIdentifier {
            button.accessibilityIdentifier(accessibilityIdentifier)
        } else {
            button
        }
    }

    private var titleText: some View {
        Text(title).publicText(PublicTextStyle(17))
    }

    @ViewBuilder private var factText: some View {
        if let fact {
            Text(fact.value)
                .publicText(PublicTextStyle(15, tabular: true),
                            color: fact.tone == .urgent ? PublicColor.amber : PublicColor.muted)
                .publicLineLimit()
        }
    }
}

public struct StationShellAccountHeader: View {
    private let fallbackTitle: String
    private let inputsOverride: PublicInputs?
    private let openSettings: (() -> Void)?
    private let openAccount: () -> Void
    @Environment(PublicStation.self) private var station: PublicStation?
    @Environment(\.stationShell) private var shell
    @State private var showsSettings = false

    public init(fallbackTitle: String = "Ridu Station", openSettings: (() -> Void)? = nil,
                openAccount: @escaping () -> Void) {
        self.fallbackTitle = fallbackTitle
        self.inputsOverride = nil
        self.openSettings = openSettings
        self.openAccount = openAccount
    }

    init(fallbackTitle: String = "Ridu Station", inputs: PublicInputs, openSettings: (() -> Void)? = nil,
         openAccount: @escaping () -> Void) {
        self.fallbackTitle = fallbackTitle
        self.inputsOverride = inputs
        self.openSettings = openSettings
        self.openAccount = openAccount
    }

    private var inputs: PublicInputs {
        inputsOverride ?? station?.inputs ?? PublicInputs(now: Date())
    }

    var avatarURL: URL? {
        inputs.account.isLinked && inputs.remoteArt ? inputs.stats?.avatarURL : nil
    }

    public var body: some View {
        HStack(spacing: 12) {
            Button {
                if shell.isOpen { shell.close(withHaptic: false) }
                openAccount()
            } label: {
                HStack(spacing: 12) {
                    avatar
                    VStack(alignment: .leading, spacing: 0) {
                        Text(inputs.account.role?.nickname ?? fallbackTitle)
                            .publicText(PublicTextStyle(22, .bold, tracking: -0.01, color: PublicColor.white, maxScale: 1.3))
                            .publicLineLimit()
                            .minimumScaleFactor(0.75)
                        if let role = inputs.account.role {
                            Text("Inter-Knot \(role.level) · \(role.region.sidebarName)")
                                .publicText(PublicTextStyle(13, color: PublicColor.muted))
                                .publicLineLimit()
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Account")
            .accessibilityIdentifier("sidebar.account")

            Button {
                if shell.isOpen { shell.close(withHaptic: false) }
                if let openSettings {
                    openSettings()
                } else {
                    showsSettings = true
                }
            } label: {
                Image(systemName: "gearshape")
                    .fixedPublicFont(.symbol(18, .medium))
                    .foregroundStyle(PublicColor.text)
                    .frame(width: 34, height: 34)
                    .stationInteractiveGlass(in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("sidebar.settings")
            .disabled(openSettings == nil && station == nil)
        }
        .frame(minHeight: 48)
        .sheet(isPresented: $showsSettings) {
            SidebarSettingsSheet()
        }
    }

    private var avatar: some View {
        PublicRemoteImage(avatarURL) {
            Image(systemName: "person.crop.circle.fill")
                .fixedPublicFont(.symbol(26))
                .foregroundStyle(PublicColor.figureDim)
        }
        .frame(width: 44, height: 44)
        .clipShape(Circle())
        .background(PublicColor.recess, in: Circle())
    }
}

public struct StationShellDestinationList<Destination: StationShellDestination>: View {
    @Binding private var selection: Destination
    private let sections: [StationShellSection<Destination>]
    private let inputsOverride: PublicInputs?
    @Environment(PublicStation.self) private var station: PublicStation?

    public init(selection: Binding<Destination>, sections: [StationShellSection<Destination>]) {
        _selection = selection
        self.sections = sections
        self.inputsOverride = nil
    }

    init(selection: Binding<Destination>, sections: [StationShellSection<Destination>], inputs: PublicInputs) {
        _selection = selection
        self.sections = sections
        self.inputsOverride = inputs
    }

    var visibleSections: [StationShellSection<Destination>] {
        sections.filter { !$0.destinations.isEmpty }
    }

    private var inputs: PublicInputs {
        inputsOverride ?? station?.inputs ?? PublicInputs(now: Date())
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(visibleSections.enumerated()), id: \.element.id) { index, section in
                if index > 0 {
                    Rectangle()
                        .fill(PublicColor.hairline)
                        .frame(height: 1)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                }
                if let title = section.title {
                    StationShellSectionHeader(title)
                        .padding(.horizontal, 18)
                        .padding(.top, index > 0 ? 2 : 0)
                        .padding(.bottom, 6)
                }
                VStack(spacing: 2) {
                    ForEach(section.destinations) { destination in
                        StationShellRow(
                            title: destination.title,
                            symbol: destination.symbol,
                            fact: destination.sidebarFact(inputs),
                            isSelected: selection == destination,
                            accessibilityIdentifier: "sidebar.\(destination.id)"
                        ) {
                            selection = destination
                        }
                    }
                }
            }
        }
    }
}

public struct StationShellBatteryFooter<ExtraFooter: View>: View {
    private let inputsOverride: PublicInputs?
    private let extraFooter: ExtraFooter
    @Environment(PublicStation.self) private var station: PublicStation?

    public init(@ViewBuilder footer: () -> ExtraFooter) {
        self.inputsOverride = nil
        self.extraFooter = footer()
    }

    init(inputs: PublicInputs, @ViewBuilder footer: () -> ExtraFooter) {
        self.inputsOverride = inputs
        self.extraFooter = footer()
    }

    private var inputs: PublicInputs {
        inputsOverride ?? station?.inputs ?? PublicInputs(now: Date())
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let reading = inputs.today?.battery, inputs.account.isLinked {
                SidebarBatteryView(reading, now: inputs.now)
                    .padding(.top, 16)
                    .padding(.bottom, 12)
            }
            extraFooter
        }
    }
}

private extension ServerRegion {
    var sidebarName: String {
        switch self {
        case .america: "America"
        case .europe: "Europe"
        case .asia: "Asia"
        case .twHKMO: "TW, HK, MO"
        }
    }
}
