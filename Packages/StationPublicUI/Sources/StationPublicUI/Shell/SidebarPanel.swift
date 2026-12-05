import StationCore
import StationDesignKit
import SwiftUI

struct SidebarPanel<Destination: StationShellDestination, Footer: View>: View {
    let selection: Destination
    let sections: [StationShellSection<Destination>]
    let inputs: PublicInputs
    let fallbackTitle: String
    let footer: Footer
    let prepareSelection: () -> Void
    let select: (Destination) -> Void
    let openAccount: () -> Void

    var visibleSections: [StationShellSection<Destination>] {
        sections.filter { !$0.destinations.isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.bottom, 23)
            ScrollView {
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
                            Text(title)
                                .fixedPublicFont(.text(11, .bold))
                                .tracking(1.1)
                                .textCase(.uppercase)
                                .foregroundStyle(PublicColor.faint)
                                .padding(.horizontal, 18)
                                .padding(.top, index > 0 ? 2 : 0)
                                .padding(.bottom, 6)
                                .accessibilityAddTraits(.isHeader)
                        }
                        VStack(spacing: 2) {
                            ForEach(section.destinations, content: row)
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)

            VStack(spacing: 0) {
                if let reading = inputs.today?.battery, inputs.account.isLinked {
                    SidebarBatteryView(battery: SidebarBattery(reading, now: inputs.now))
                        .padding(.top, 16)
                        .padding(.bottom, 12)
                }
                footer
            }
            .padding(.horizontal, 30)
        }
        .accessibilityIdentifier("sidebar")
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.circle.fill")
                .fixedPublicFont(.symbol(26))
                .foregroundStyle(PublicColor.figureDim)
                .frame(width: 44, height: 44)
                .background(PublicColor.recess, in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                Text(inputs.account.role?.nickname ?? fallbackTitle)
                    .fixedPublicFont(.text(26, .bold))
                    .foregroundStyle(PublicColor.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let role = inputs.account.role {
                    Text("Inter-Knot \(role.level) · \(role.region.sidebarName)")
                        .fixedPublicFont(.text(13))
                        .foregroundStyle(PublicColor.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: openAccount) {
                Image(systemName: "gearshape")
                    .fixedPublicFont(.symbol(18, .medium))
                    .foregroundStyle(PublicColor.text)
                    .frame(width: 34, height: 34)
                    .background(PublicColor.bezel, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Account")
        }
        .frame(minHeight: 48)
    }

    private func row(_ destination: Destination) -> some View {
        let selected = selection == destination
        return Button { select(destination) } label: {
            HStack(spacing: 13) {
                Image(systemName: destination.symbol)
                    .fixedPublicFont(.symbol(19))
                    .frame(width: 20)
                    .accessibilityHidden(true)
                Text(destination.title)
                    .fixedPublicFont(.text(17))
                Spacer(minLength: 4)
                if let fact = destination.sidebarFact(inputs) {
                    Text(fact.value)
                        .fixedPublicFont(.text(15, tabular: true))
                        .foregroundStyle(fact.tone == .urgent ? PublicColor.amber : PublicColor.muted)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(PublicColor.text)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(selected ? PublicColor.sidebarSelection : .clear,
                        in: RoundedRectangle(cornerRadius: PublicRadius.sidebarRow))
            .contentShape(Rectangle())
        }
        .buttonStyle(SidebarButtonStyle(prepare: selected ? {} : prepareSelection))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("sidebar.\(destination.id)")
    }
}

struct SidebarButtonStyle: ButtonStyle {
    let prepare: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : 1)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { prepare() }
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
