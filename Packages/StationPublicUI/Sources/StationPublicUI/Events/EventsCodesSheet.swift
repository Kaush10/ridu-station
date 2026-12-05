import StationCore
import StationDesignKit
import SwiftUI

/// Paper `1IGY-1`.
struct EventsCodesSheet: View {
    @Environment(PublicStation.self) private var station
    @Environment(EventsRedeemQueue.self) private var queue
    @State private var adding = false
    @State private var entry = ""
    @State private var added: [CodeRedemption.Code] = []
    @State private var showsAccount = false

    var body: some View {
        let inputs = station.inputs
        let codes = EventsBoard(inputs).codes
        let format = EventsFormat(region: inputs.region)
        let mine = addedCodes(inputs, catalog: codes)
        PublicSheet("Redemption codes", size: .full) {
            VStack(alignment: .leading, spacing: 10) {
                if !codes.new.isEmpty || !mine.isEmpty {
                    header("New", count: codes.newPolychromes > 0 ? EventsFormat.polychromes(codes.newPolychromes) : nil)
                    PublicWell(padding: EdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 12), radius: 16) {
                        VStack(spacing: 0) {
                            ForEach(Array((codes.new + mine).enumerated()), id: \.element.id) { index, code in
                                if index > 0 { EventsHairline(color: EventsStyle.hairline) }
                                let line = EventsCodeLine(code, now: inputs.now, format: format, queued: queue.isQueued(code.code))
                                EventsCodeRow(code: code, line: line, place: .sheet)
                                    .contentShape(Rectangle())
                                    .onTapGesture { if line.needsAccount { showsAccount = true } }
                            }
                        }
                    }
                    EventsRedeemBay(codes: codes, place: .sheet) { showsAccount = true }
                        .padding(EdgeInsets(top: 4, leading: 0, bottom: 6, trailing: 0))
                } else {
                    Text("No new codes. New ones show here when the public list adds them.")
                        .publicText(EventsStyle.summary)
                        .padding(.horizontal, 4)
                }
                if !codes.redeemed.isEmpty {
                    header("Redeemed", count: nil).padding(.top, 8)
                    history(codes.redeemed, now: inputs.now, format: format)
                }
                if !codes.expired.isEmpty {
                    header("Expired", count: "\(codes.expired.count)").padding(.top, 8)
                    history(codes.expired, now: inputs.now, format: format)
                }
                Text("From the public codes list · checked \(checked(codes.checkedAt, now: inputs.now, format: format))")
                    .publicText(EventsStyle.footnote)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
            }
            .padding(.top, 4)
        } action: {
            Button("Add a code", systemImage: "plus") { adding = true }
                .disabled(!codes.canRedeem)
        }
        .alert("Redeem a code", isPresented: $adding) {
            TextField("Code", text: $entry)
                #if os(iOS)
                .textInputAutocapitalization(.characters)
                #endif
                .autocorrectionDisabled()
            Button("Redeem") { redeem(entry) }
            Button("Cancel", role: .cancel) { entry = "" }
        } message: {
            Text("HoYoLAB sends its rewards to \(EventsFormat.uidLine(codes.uid, region: codes.region)).")
        }
        .sheet(isPresented: $showsAccount) { PublicAccountSheet() }
    }

    private func header(_ title: String, count: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).publicText(EventsStyle.groupTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let count { Text(count).publicText(EventsStyle.groupCount).contentTransition(.numericText()) }
        }
        .padding(.horizontal, 4)
    }

    private func history(_ codes: [EventsBoard.Code], now: Date, format: EventsFormat) -> some View {
        PublicWell(padding: EdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14), radius: 16) {
            VStack(spacing: 0) {
                ForEach(Array(codes.enumerated()), id: \.element.id) { index, code in
                    if index > 0 { EventsHairline(color: EventsStyle.hairline) }
                    EventsHistoryRow(line: EventsCodeLine(code, now: now, format: format))
                }
            }
        }
    }

    private func addedCodes(_ inputs: PublicInputs, catalog codes: EventsBoard.Codes) -> [EventsBoard.Code] {
        let listed = Set((codes.new + codes.redeemed + codes.expired).map(\.code))
        return added.filter { !listed.contains($0.rawValue) }.map { code in
            EventsBoard.Code(code: code.rawValue, rewards: [], expires: nil, status: .new(inputs.redemption(of: code)))
        }
    }

    private func redeem(_ text: String) {
        entry = ""
        guard let code = CodeRedemption.Code(rawValue: text) else { return }
        if !added.contains(code) { added.append(code) }
        Task { await queue.redeem([code], with: station) }
    }

    private func checked(_ date: Date, now: Date, format: EventsFormat) -> String {
        format.startOfDay(date) == format.startOfDay(now) ? format.time(date) : format.day(date)
    }
}
