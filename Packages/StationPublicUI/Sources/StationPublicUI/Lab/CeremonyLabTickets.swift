#if DEBUG || TESTFLIGHT
import Foundation
import StationCore
import StationDesignKit
import SwiftUI

/// The ticket catalog as Ceremony Lab lists it.
enum CeremonyLabTickets {
    struct Month: Identifiable {
        let id: Int
        let name: String
        let tickets: [InterKnotTicketCatalog.Ticket]

        var count: String { "\(tickets.count) tickets" }
    }

    static let months = (1...12).map {
        Month(id: $0, name: monthNames[$0 - 1], tickets: InterKnotTicketCatalog.tickets(forMonth: $0))
    }

    private static let monthNames: [String] = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar.monthSymbols
    }()

    /// The catalog ticket with this stem. Nil for no pick, or for a saved one the catalog no longer has.
    static func ticket(_ stem: String) -> InterKnotTicketCatalog.Ticket? {
        InterKnotTicketCatalog.tickets.first { $0.stem == stem }
    }

    /// The wiki leaves the year off a month's first edition. The game opened in July 2024, so those run through June 2025.
    static func edition(of ticket: InterKnotTicketCatalog.Ticket) -> String {
        if ticket.sourceFile.hasPrefix("Festival_Edition") { return "Festival Edition" }
        let last = ticket.sourceFile.split(separator: ".")[0].split(separator: "_").last
        return last.flatMap { Int($0) }.map(String.init) ?? (ticket.month < 7 ? "2025" : "2024")
    }

    static func title(of ticket: InterKnotTicketCatalog.Ticket) -> String {
        "\(monthNames[ticket.month - 1]) \(edition(of: ticket))"
    }
}

extension PublicStation {
    /// Ceremony Lab's picked ticket. The day's own ticket stands in with no pick, or when the picked art can't load.
    func interKnotTicketArt(on day: GameDay, labTicket stem: String) async -> TodayPassArt? {
        if let ticket = CeremonyLabTickets.ticket(stem), let art = await interKnotTicketArt(for: ticket) { return art }
        return await interKnotTicketArt(on: day)
    }

    func interKnotTicketArt(for ticket: InterKnotTicketCatalog.Ticket) async -> TodayPassArt? {
        guard inputs.remoteArt else { return nil }
        return await Self.loadLabTicketArt(interKnotMedia, for: ticket)
    }

    @concurrent nonisolated private static func loadLabTicketArt(
        _ client: InterKnotMediaClient, for ticket: InterKnotTicketCatalog.Ticket
    ) async -> TodayPassArt? {
        await client.cutout(for: ticket).flatMap(TodayPassArt.init)
    }
}

/// The ticket Today's pass shows, with the way to pick another and the way back to the daily turn.
struct CeremonyLabTicketPicker: View {
    @AppStorage(TodayPass.labTicketKey) private var labTicket = ""
    @State private var browses = false

    var body: some View {
        let picked = CeremonyLabTickets.ticket(labTicket)
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent {
                Text(picked.map(CeremonyLabTickets.title) ?? "Automatic (Today)")
                    .publicText(PublicType.rowTitle)
                    .accessibilityIdentifier("public.lab.ticket.shown")
            } label: {
                Text("Pass Ticket").publicText(PublicType.rowTitle)
                Text("Art on Today’s pass").publicText(PublicType.detail)
            }
            CeremonyLabTicketArt(ticket: picked, bodyWidth: 240)
                .frame(maxWidth: .infinity)
            Button("Browse \(InterKnotTicketCatalog.tickets.count) Tickets") { browses = true }
                .buttonStyle(.publicKey(.lit, fillsWidth: true))
                .accessibilityIdentifier("public.lab.ticket.browse")
            CeremonyLabTicketReset(labTicket: $labTicket)
        }
        .sheet(isPresented: $browses) { CeremonyLabTicketBrowser(labTicket: $labTicket) }
    }
}

private struct CeremonyLabTicketReset: View {
    @Binding var labTicket: String

    var body: some View {
        Button("Automatic (Today)") { labTicket = "" }
            .buttonStyle(.publicKey(.metal, fillsWidth: true))
            .disabled(CeremonyLabTickets.ticket(labTicket) == nil)
            .accessibilityIdentifier("public.lab.ticket.automatic")
    }
}

struct CeremonyLabTicketBrowser: View {
    @Binding var labTicket: String

    var body: some View {
        let picked = CeremonyLabTickets.ticket(labTicket)
        StationDrawer(.workspace) {
            StationDrawerHeader("Pass Tickets", subtitle: picked.map { "Picked \(CeremonyLabTickets.title(of: $0))" }
                ?? "Today shows its daily ticket")
            CeremonyLabTicketReset(labTicket: $labTicket)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                ForEach(CeremonyLabTickets.months) { month in
                    Section {
                        ForEach(month.tickets, id: \.stem, content: tile)
                    } header: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(month.name).publicText(PublicType.rowTitle)
                            Spacer()
                            Text(month.count).publicText(PublicType.detail)
                        }
                        .padding(.top, 12)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                    }
                }
            }
        }
    }

    private func tile(_ ticket: InterKnotTicketCatalog.Ticket) -> some View {
        let isSelected = ticket.stem == labTicket
        return Button { labTicket = ticket.stem } label: {
            VStack(spacing: 8) {
                CeremonyLabTicketArt(ticket: ticket, bodyWidth: 124)
                HStack(spacing: 6) {
                    Text(CeremonyLabTickets.edition(of: ticket)).publicText(PublicType.rowTitle)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(PublicColor.actionGreen)
                    }
                }
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .publicSurface(.well(radius: PublicRadius.slab))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(PublicHaptics.selection, trigger: isSelected) { _, now in now }
        .accessibilityLabel(CeremonyLabTickets.title(of: ticket))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("public.lab.ticket.\(ticket.stem)")
    }
}

/// One ticket's cutout with its overhang, or the day's own with no ticket given. Every ticket's body lines up.
private struct CeremonyLabTicketArt: View {
    let ticket: InterKnotTicketCatalog.Ticket?
    let bodyWidth: CGFloat
    @State private var art: TodayPassArt?
    @State private var failed = false
    @Environment(PublicStation.self) private var station

    var body: some View {
        let scale = bodyWidth / InterKnotTicketCatalog.Geometry.bodySize.width
        Color.clear
            .frame(width: bodyWidth, height: InterKnotTicketCatalog.Geometry.bodySize.height * scale)
            .overlay(alignment: .topLeading) {
                if let art { TodayTicketArt(art: art, bodyWidth: bodyWidth, bodyY: 0) }
            }
            .overlay {
                if failed {
                    Text("Couldn’t load").publicText(PublicType.detail)
                } else if art == nil {
                    ProgressView()
                }
            }
            // Room for the tallest art in the catalog above the body, and the Festival Edition's below it.
            .padding(.top, 94 * scale)
            .padding(.bottom, 28 * scale)
            .task(id: ticket) { await load() }
    }

    private func load() async {
        failed = false
        let loaded = if let ticket {
            await station.interKnotTicketArt(for: ticket)
        } else {
            await station.interKnotTicketArt(on: station.inputs.clock.day(containing: station.inputs.now))
        }
        guard !Task.isCancelled else { return }
        art = loaded
        failed = loaded == nil
    }
}
#endif
