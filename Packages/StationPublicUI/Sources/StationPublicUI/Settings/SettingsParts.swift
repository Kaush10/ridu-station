import StationDesignKit
import SwiftUI

struct SettingsSection: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title.uppercased())
            .publicText(PublicType.kicker)
            .padding(EdgeInsets(top: 18, leading: 4, bottom: 8, trailing: 4))
            .accessibilityAddTraits(.isHeader)
    }
}

struct SettingsWell<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { StationHairline() }
                    row
                }
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .publicSurface(.well(radius: PublicRadius.slab))
    }
}

struct SettingsFooter: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .publicText(PublicTextStyle(12.5, color: PublicColor.muted))
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 4))
    }
}

struct SettingsLampNote: View {
    let lamp: AccountBoard.Lamp
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            AccountLamp(lamp: lamp, size: 6)
            Text(text)
                .publicText(PublicTextStyle(12.5, color: PublicColor.muted))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct SettingsValueRow: View {
    let title: String
    let value: String
    var tabular = true

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .publicText(PublicTextStyle(15, .medium))
            Spacer(minLength: 8)
            Text(value)
                .publicText(PublicTextStyle(15, tabular: tabular, color: PublicColor.muted))
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 8)
        .frame(minHeight: PublicMetric.tap)
        .accessibilityElement(children: .combine)
    }
}

struct SettingsRowLabel: View {
    let title: String
    let symbol: String
    var symbolSize: CGFloat = 15

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .publicText(PublicTextStyle(15, .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: symbol)
                .fixedPublicFont(.symbol(symbolSize, .semibold))
                .foregroundStyle(PublicColor.muted)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .frame(minHeight: PublicMetric.tap)
        .contentShape(Rectangle())
    }
}

struct SettingsActionRow: View {
    let title: String
    let symbol: String
    var symbolSize: CGFloat = 16
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SettingsRowLabel(title: title, symbol: symbol, symbolSize: symbolSize)
        }
        .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
    }
}

struct SettingsLinkRow: View {
    let title: String
    let destination: URL

    var body: some View {
        Link(destination: destination) {
            SettingsRowLabel(title: title, symbol: "arrow.up.right", symbolSize: 13)
        }
        .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
    }
}

struct SettingsNoticeRow: View {
    let lamp: AccountBoard.Lamp
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            AccountLamp(lamp: lamp, size: 6)
            Text(text)
                .publicText(PublicTextStyle(14))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}
