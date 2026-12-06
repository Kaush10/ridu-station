import StationCore
import StationDesignKit
import SwiftUI

struct DriveDiscInspectSheet: View {
    let discID: Int?
    let discName: String
    let root: PublicRoot
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        let inputs = station.inputs
        let board = DriveDiscInspectBoard(inputs, id: discID, name: discName)

        StationDrawer(.heroPeek) {
            if let savedAt = board.offlineSavedAt {
                StationOfflinePill(savedText: CodexFormat.savedTime(savedAt, timeZone: inputs.region.timeZone))
            }
            VStack(alignment: .leading, spacing: 14) {
                headerSlab(board)
                twoPieceSection(board)
            }
            .stationHero()
            if !board.fourPiece.text.isEmpty {
                StructuredMechanicCard(
                    kicker: "4-Piece Set Bonus",
                    title: "4pc Effect",
                    signalText: board.domain?.rawValue,
                    mechanic: board.fourPiece
                )
            }
            equippedSection(board)
        }
        .task(id: "\(discID ?? -1)|\(discName)") {
            await station.loadDriveDisc(id: discID, name: discName)
        }
        .task(id: station.inputs.uid) {
            await loadRosterIfNeeded()
        }
    }

    private func loadRosterIfNeeded() async {
        if station.inputs.roster?.builtAgents.isEmpty ?? true {
            await station.readAgents()
        }
    }

    private func headerSlab(_ board: DriveDiscInspectBoard) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                AgentsDiscGlyph(set: board.name, size: 54)
                    .frame(width: 62, height: 62)
                    .publicSurface(.well(radius: 31))

                VStack(alignment: .leading, spacing: 6) {
                    Text(board.name)
                        .publicText(CodexStyle.sectionTitle)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let domainChip = board.domainChipLabel {
                        CodexBadgeChip(label: domainChip, color: PublicColor.figureDim)
                            .accessibilityIdentifier("driveDisc.domainChip")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let partner = board.partner {
                EndgameHairline()
                Button {
                    navigation.present(.driveDisc(id: partner.id, name: partner.name), on: root)
                } label: {
                    HStack(spacing: 10) {
                        AgentsDiscGlyph(set: partner.name, size: 24)
                        Text("Paired in stage · \(partner.name)")
                            .publicText(CodexStyle.detail, color: PublicColor.figureDim)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").publicText(CodexStyle.muted)
                    }
                    .frame(minHeight: 32)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .publicSurface(.slab())
    }

    private func twoPieceSection(_ board: DriveDiscInspectBoard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("2-PIECE SET BONUS").publicText(CodexStyle.kicker)
            if !board.twoPiece.text.isEmpty {
                StructuredMechanicVerbatim(mechanic: board.twoPiece)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .publicSurface(CodexStyle.searchWell)
            } else {
                Text("No 2-piece description cached yet.").publicText(CodexStyle.detail)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
    }

    private func equippedSection(_ board: DriveDiscInspectBoard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("EQUIPPED BY").publicText(CodexStyle.kicker)
                Spacer(minLength: 8)
                Text("\(board.wearers.count)").publicText(CodexStyle.muted)
            }

            if board.wearers.isEmpty {
                Text("No synced agent currently wears this Drive Disc set.")
                    .publicText(CodexStyle.detail)
            } else {
                PublicFlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(board.wearers) { wearer in
                        HStack(spacing: 8) {
                            AgentsPortrait(name: wearer.name, art: wearer.art, attribute: wearer.attribute,
                                           radius: 13, depth: .strip, monogram: 10)
                                .frame(width: 26, height: 26)
                                .clipShape(Circle())
                            Text(wearer.name).publicText(CodexStyle.bodyStrong)
                            Text("\(wearer.pieces)pc").publicText(CodexStyle.muted)
                        }
                        .padding(EdgeInsets(top: 5, leading: 6, bottom: 5, trailing: 10))
                        .publicSurface(CodexStyle.searchWell)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
    }
}
