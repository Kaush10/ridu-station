import StationCore
import StationDesignKit
import SwiftUI

struct EndgameSavedScansMenu: View {
    let saved: EndgameSquadScanSavedGroups
    let format: EndgameFormat
    var compact: Bool = true
    var dimmed: Bool = false
    let onSelectRecord: (EndgameScanRecord) -> Void
    /// Nil when there is no roster to scan.
    let onStartNewScan: (() -> Void)?

    var body: some View {
        Menu {
            if !saved.thisCycle.isEmpty {
                Section("This cycle") {
                    ForEach(saved.thisCycle, id: \.self) { record in
                        Button(EndgameSquadScanPlanner.recordTitle(record, format: format)) {
                            onSelectRecord(record)
                        }
                    }
                }
            }
            if !saved.earlierCycles.isEmpty {
                Section("Earlier cycles") {
                    ForEach(saved.earlierCycles, id: \.self) { record in
                        Button(EndgameSquadScanPlanner.recordTitle(record, format: format)) {
                            onSelectRecord(record)
                        }
                    }
                }
            }
            if saved.isEmpty {
                Text("No saved scans yet")
            }
            if let onStartNewScan {
                Divider()
                Button("New Squad Scan", systemImage: "viewfinder") {
                    onStartNewScan()
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text("Saved scans")
                    .publicText(compact ? EndgameStyle.scanMenuCompact : EndgameStyle.scanMenuBar)
                    .lineLimit(1)
                    .fixedSize()
                Image(systemName: "chevron.up.chevron.down")
                    .fixedPublicFont(.symbol(compact ? 10.5 : 11.5, .semibold))
                    .foregroundStyle(PublicColor.detail)
            }
            .frame(minHeight: compact ? 26 : 44)
            .publicHitOutset(horizontal: 8, vertical: compact ? 9 : 0)
            .opacity(dimmed ? 0.35 : 1)
        }
        .buttonStyle(.plain)
        .disabled(dimmed)
        .accessibilityLabel("Saved scans")
        .accessibilityIdentifier("endgame.squadScan.savedScansMenu")
    }
}

struct EndgameSquadScanPreBattleEntry: View {
    let bosses: [EndgameBossCard]
    let saved: EndgameSquadScanSavedGroups
    let format: EndgameFormat
    let onOpenScan: () -> Void
    let onSelectSaved: (EndgameScanRecord) -> Void
    @State private var tapCount = 0

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            EndgameSavedScansMenu(
                saved: saved,
                format: format,
                compact: true,
                onSelectRecord: onSelectSaved,
                onStartNewScan: triggerOpen
            )
            .padding(.horizontal, 4)

            Button(action: triggerOpen) {
                HStack(spacing: 14) {
                    EndgameSquadScanMiniWell(bosses: bosses, compact: false)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Run Squad Scan")
                            .publicText(EndgameStyle.scanEntryTitle)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Three boss squads, no repeated agents")
                            .publicText(EndgameStyle.detail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                    ZStack {
                        PublicSurface.metalKey(shape: .capsule).equatable()
                        Image(systemName: "arrow.right")
                            .fixedPublicFont(.symbol(14, .bold))
                            .foregroundStyle(PublicColor.text)
                    }
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)
                }
                .padding(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 16))
                .publicSurface(.slab())
                .contentShape(.rect(cornerRadius: PublicRadius.slab))
            }
            .buttonStyle(EndgamePressStyle())
            .sensoryFeedback(PublicHaptics.metalKey, trigger: tapCount)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Run Squad Scan. Three boss squads, no repeated agents.")
            .accessibilityIdentifier("endgame.squadScan.entryCard")
        }
    }

    private func triggerOpen() {
        tapCount += 1
        onOpenScan()
    }
}

struct EndgameSquadScanFoldedRow: View {
    let bosses: [EndgameBossCard]
    let saved: EndgameSquadScanSavedGroups
    let format: EndgameFormat
    let onOpenScan: () -> Void
    let onSelectSaved: (EndgameScanRecord) -> Void
    @State private var tapCount = 0

    var body: some View {
        HStack(spacing: 12) {
            Button(action: triggerOpen) {
                HStack(spacing: 12) {
                    EndgameSquadScanMiniWell(bosses: bosses, compact: true)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Run Squad Scan")
                            .publicText(EndgameStyle.scanFoldedTitle)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(saved.thisCycle.isEmpty ? "Cleared · scan again" : "Cleared · squads saved")
                            .publicText(EndgameStyle.muted)
                            .lineLimit(1)
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(EndgamePressStyle())
            .sensoryFeedback(PublicHaptics.metalKey, trigger: tapCount)
            .accessibilityLabel("Run Squad Scan. \(saved.thisCycle.isEmpty ? "Cleared, scan again" : "Cleared, squads saved").")
            .accessibilityIdentifier("endgame.squadScan.foldedRow")

            EndgameSavedScansMenu(
                saved: saved,
                format: format,
                compact: true,
                onSelectRecord: onSelectSaved,
                onStartNewScan: triggerOpen
            )
        }
        .padding(EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 14))
        .frame(height: 56)
        .publicSurface(Self.foldedSurface)
    }

    private static let foldedSurface = PublicSurface(
        shape: .continuous(PublicRadius.tile),
        paints: [.vertical([(0x232528FF, 0), (0x1C1D20FF, 1)])],
        shadows: [
            .inset(0, 1, 0, 0, 0xFFFFFF1F),
            .inset(0, 0, 0, 1, 0xFFFFFF0D),
            .outer(0, 0, 0, 1, 0x000000FF),
        ]
    )

    private func triggerOpen() {
        tapCount += 1
        onOpenScan()
    }
}

private struct EndgameSquadScanMiniWell: View {
    let bosses: [EndgameBossCard]
    let compact: Bool

    var body: some View {
        let wellRadius = compact ? PublicRadius.lcd : PublicRadius.instrument
        let sliceRadius = compact ? EndgameStyle.scanMiniSliceRadius : PublicRadius.lcd
        let wellSize = compact ? CGSize(width: 58, height: 36) : CGSize(width: 112, height: 68)
        let padding: CGFloat = compact ? 3 : 4
        let gap: CGFloat = compact ? 2 : 3
        let items = Array(bosses.prefix(3))

        ZStack {
            HStack(spacing: gap) {
                ForEach(items) { boss in
                    slice(for: boss, radius: sliceRadius)
                }
            }
            .padding(padding)

            CRTGlass(radius: wellRadius, depth: .strip).equatable()

            if !compact {
                LinearGradient(
                    stops: [
                        .init(color: PublicColor.lcdInk.opacity(0), location: 0),
                        .init(color: EndgameStyle.scanPhosphorSweep, location: 0.5),
                        .init(color: PublicColor.lcdInk.opacity(0), location: 1),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 2)
                .publicGlow(PublicColor.lcdGlow, radius: 3)
                .padding(.horizontal, 4)
                .offset(y: 6)
            }
        }
        .frame(width: wellSize.width, height: wellSize.height)
        .background {
            PublicSurface(
                shape: .rounded(wellRadius),
                paints: [.solid(PublicColor.lcdGlass)],
                shadows: [
                    .inset(0, 2, 2, 0, 0x000000E6),
                    .inset(0, 0, 0, 1, 0xFFFFFF0D),
                    .outer(0, 1, 0, 0, 0xFFFFFF12),
                ]
            )
            .equatable()
        }
        .clipShape(.rect(cornerRadius: wellRadius))
        .accessibilityHidden(true)
    }

    private func slice(for boss: EndgameBossCard, radius: CGFloat) -> some View {
        let palette = EndgameStagePalette.forAttribute(boss.weaknesses.first)
        return ZStack {
            RadialGradient(
                stops: [
                    .init(color: palette.core, location: 0),
                    .init(color: palette.mid, location: 0.46),
                    .init(color: palette.deep, location: 1),
                ],
                center: UnitPoint(x: 0.5, y: 0.8),
                startRadius: 0,
                endRadius: compact ? 26 : 52
            )
            PublicRemoteImage(boss.art, focus: UnitPoint(x: 0.5, y: 0.3))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(.rect(cornerRadius: radius))
    }
}

struct EndgameSquadGradeLamp: View {
    let grade: EndgameSquadScanGrade?
    var width: CGFloat = 16
    var height: CGFloat = 4
    var isScanning: Bool = false

    var body: some View {
        surface
            .equatable()
            .frame(width: width, height: height)
            .accessibilityHidden(true)
    }

    private var surface: PublicSurface {
        let bezel = PublicShadow.outer(0, 0, 0, 2, 0x0D0E10FF)
        if isScanning {
            return PublicSurface(
                shape: .rounded(EndgameStyle.scanLampRadius),
                paints: [.solid(EndgameStyle.scanLampSweep)],
                shadows: [bezel, .outer(0, 0, 8, 0, 0xFFFFFF33)]
            )
        }
        switch grade {
        case .excellent:
            return PublicSurface(
                shape: .rounded(EndgameStyle.scanLampRadius),
                paints: [.horizontal([(0x26A641FF, 0), (0x39D353FF, 0.5), (0x26A641FF, 1)])],
                shadows: [bezel, .outer(0, 0, 8, 0, 0x39D3538C)]
            )
        case .great:
            return PublicSurface(
                shape: .rounded(EndgameStyle.scanLampRadius),
                paints: [.horizontal([(0x2A45D6FF, 0), (0x5B82FFFF, 0.5), (0x2A45D6FF, 1)])],
                shadows: [bezel, .outer(0, 0, 8, 0, 0x3D6BFF8C)]
            )
        case .good:
            return PublicSurface(
                shape: .rounded(EndgameStyle.scanLampRadius),
                paints: [.solid(EndgameStyle.scanLampGood)],
                shadows: [bezel, .outer(0, 0, 6, 0, 0xFFFFFF40)]
            )
        case .ok, nil:
            return PublicSurface(
                shape: .rounded(EndgameStyle.scanLampRadius),
                paints: [.vertical([(0x26282CFF, 0), (0x3A3D42FF, 0.55), (0x4A4D53FF, 1)])],
                shadows: [.inset(0, 1, 1, 0, 0x000000B3), bezel, .outer(0, 1, 0, 0, 0xFFFFFF1A)]
            )
        case .weak:
            return PublicSurface(
                shape: .rounded(EndgameStyle.scanLampRadius),
                paints: [.horizontal([(0xB5342BFF, 0), (0xE5534BFF, 0.5), (0xB5342BFF, 1)])],
                shadows: [bezel, .outer(0, 0, 8, 0, 0xE5534B8C)]
            )
        }
    }
}
