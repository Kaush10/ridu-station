import StationCore
import StationDesignKit
import SwiftUI

struct AccountColdStart: View {
    let board: AccountBoard
    @Binding var open: PublicAccountPage?
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var retrying = false
    @State private var exporting = false
    @State private var importing = false
    @State private var regionTouches = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(spacing: 20) {
                        Text("Ridu Station")
                            .publicText(PublicTextStyle(34, .bold, expanded: true, tracking: -0.02, maxScale: 1.3))
                            .frame(maxWidth: .infinity)
                            .accessibilityAddTraits(.isHeader)
                        PublicSlab {
                            VStack(alignment: .leading, spacing: 14) {
                                kicker.padding(.horizontal, 4)
                                Text(board.isOffline ? "Turn off Airplane Mode or join Wi-Fi to reach HoYoLAB."
                                                     : "Battery, dailies and endgame come from HoYoLAB. Builds can come from an Enka showcase alone.")
                                    .publicText(PublicTextStyle(14, color: PublicColor.detail))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 4)
                                keys
                            }
                        }
                        .animation(PublicMotion.unlessReduced(PublicMotion.reveal, reduceMotion), value: board.isOffline)
                        Text(board.isOffline ? "Once linked, the app opens offline on the last read and counts battery on the phone."
                                             : "You sign in on HoYoLAB's own page. This app keeps the session, never the password.")
                            .publicText(PublicTextStyle(12.5, color: PublicColor.muted))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 12)
                    }
                    .padding(.top, 12)

                    serverRegion
                    notify
                    backup
                    AccountAboutSection(compliance: board.compliance)
                }
                .padding(EdgeInsets(top: 0, leading: PublicMetric.gutter, bottom: 32, trailing: PublicMetric.gutter))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .accountBackupTransfer(exporting: $exporting, importing: $importing, isFrontmost: open == nil)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(PublicColor.ground)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var serverRegion: some View {
        AccountSection(title: "Server region")
        AccountList {
            AccountRow(title: "Server", detail: "Sets daily reset, banner, and event timers") {
                Menu {
                    Picker("Server region", selection: regionSelection) {
                        ForEach(ServerRegion.allCases, id: \.self) { region in
                            Text(EventsFormat.regionName(region)).tag(region)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(EventsFormat.regionName(board.region))
                            .publicText(PublicTextStyle(15, color: PublicColor.detail))
                        Image(systemName: "chevron.up.chevron.down")
                            .fixedPublicFont(.symbol(12, .semibold))
                            .foregroundStyle(PublicColor.muted)
                    }
                    .frame(minHeight: PublicMetric.tap)
                    .contentShape(Rectangle())
                }
                .sensoryFeedback(PublicHaptics.selection, trigger: regionTouches)
            }
        }
    }

    private var regionSelection: Binding<ServerRegion> {
        Binding(get: { board.region }, set: { region in
            regionTouches += 1
            Task { await station.setFallbackRegion(region) }
        })
    }

    @ViewBuilder private var notify: some View {
        let row = board.doubleDropsNotify
        AccountSection(title: "Notify me")
        AccountList {
            AccountRow(title: row.title, detail: row.detail) {
                Toggle(row.title, isOn: Binding(get: { row.isOn }, set: { isOn in
                    var settings = station.inputs.notify
                    settings[row.kind] = isOn
                    Task { await station.setNotify(settings) }
                }))
                .labelsHidden()
                .disabled(!row.isEnabled)
            }
        }
        .tint(PublicColor.actionGreen)
        if board.alertsSystemDisabled {
            AccountSettingsNote(note: "Alerts are off for this app in iOS Settings.", showsSettingsLink: true)
        }
    }

    @ViewBuilder private var backup: some View {
        AccountSection(title: "Backup & restore")
        AccountList {
            Button { open = .backup } label: {
                AccountRow(title: "JSON backup", detail: board.backup.detail, lamp: board.backup.lamp) {
                    AccountChevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { importing = true } label: {
                AccountKeyLabel(title: "Import JSON backup", symbol: "square.and.arrow.down")
            }
            .buttonStyle(AccountKeyStyle(kind: .metal, size: .capsule))
            .padding(.vertical, 14)
        }
    }

    private var kicker: some View {
        HStack(spacing: 10) {
            Text(board.isOffline ? "YOU'RE OFFLINE" : "LINK YOUR PROXY").publicText(PublicType.kicker)
            Spacer(minLength: 8)
            if board.isOffline {
                AccountLamp(lamp: .red, size: 10)
            } else {
                HStack(spacing: 8) {
                    ForEach(0..<4, id: \.self) { _ in PublicBulbLamp(lit: false) }
                }
                .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder private var keys: some View {
        if board.isOffline {
            Button("Try again") {
                retrying = true
                Task {
                    await station.refresh()
                    retrying = false
                }
            }
            .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(50)))
            .disabled(retrying)
        } else {
            VStack(spacing: 10) {
                Button("Sign in with HoYoLAB") { open = .signIn }
                    .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(50)))
                Button("Use a showcase UID") { open = .uid }
                    .buttonStyle(AccountKeyStyle(kind: .metal, size: .slab(50)))
            }
        }
    }
}
