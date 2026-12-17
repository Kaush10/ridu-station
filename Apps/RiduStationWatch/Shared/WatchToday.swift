import ImageIO
import StationCore
import SwiftUI

struct WatchToday: View {
    static let artMaxPixelSize = 320

    let snapshot: WatchStationSnapshot
    let date: Date
    let claim: WatchStationState.Claim
    let checkIn: () -> Void
    @State private var decodedArt: (data: Data, image: CGImage?)?
    #if RIDU_PAID_PASS
    @AppStorage("station.watch.finish") private var picked = WatchFinish.stock
    @State private var showingFinishes = false
    private var finish: WatchFinish { snapshot.finishesUnlocked == true ? picked : .stock }
    #else
    private let finish = WatchFinish.stock
    #endif

    private var checkedInImage: CGImage? {
        guard let data = snapshot.checkedInArt else { return nil }
        if decodedArt?.data == data { return decodedArt?.image }
        return Self.art(data)
    }

    var body: some View {
        VStack(spacing: 6) {
            if let battery = snapshot.battery {
                let glance = BatteryGlance(battery, at: date)
                if snapshot.isEstimate == true || date.timeIntervalSince(snapshot.syncedAt) >= 86400 {
                    ZStack {
                        BayRing(fractions: glance.fractions, tint: WatchColor.steel, lineWidth: 6)
                        Text("\(glance.value)").font(WatchType.hero)
                    }.frame(width: 96, height: 96)
                    Text("Estimated").font(WatchType.action)
                    Text("Last sync \(snapshot.syncedAt.formatted(date: .omitted, time: .shortened))")
                    if let time = glance.fullTime { Text("Full at \(time)") }
                } else if let today = snapshot.dailies, today.isCurrent(at: date), today.checkInSignedToday == true,
                          finish == .stock, let image = checkedInImage {
                    gauge(glance) {
                        ZStack(alignment: .leading) {
                            GeometryReader { proxy in
                                Image(decorative: image, scale: 1).resizable().scaledToFill()
                                    .frame(width: proxy.size.width, height: proxy.size.height).clipped()
                            }
                            LinearGradient(colors: [WatchColor.ground, .clear], startPoint: .leading, endPoint: .trailing)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(glance.value)").font(WatchType.hero)
                                Text(glance.fullTime.map { "Full at " + $0 } ?? glance.status)
                                BayBars(fractions: glance.fractions, tint: glance.tone.color)
                            }.padding(10)
                        }.frame(height: 114).clipShape(.rect(cornerRadius: WatchRadius.well))
                    }
                    Label("Checked In", systemImage: "checkmark.seal").foregroundStyle(WatchColor.phosphor)
                    if let bonus = snapshot.bonus(at: date) {
                        Text("2× " + bonus.title).foregroundStyle(WatchColor.lime)
                    } else if let days = today.interKnotDaysLeft { Text("Inter-Knot Pass · \(days)d") }
                } else {
                    gauge(glance) { WatchGauge(glance: glance, finish: finish) }
                    if let today = snapshot.dailies, today.isCurrent(at: date) {
                        rituals(today)
                        if let bonus = snapshot.bonus(at: date) {
                            HStack {
                                Label("2× " + bonus.title, systemImage: "cup.and.saucer")
                                Spacer(minLength: 2)
                                Text(WatchCountdown.coarse(bonus.closesAt.timeIntervalSince(date)))
                            }.foregroundStyle(WatchColor.lime)
                        } else if let days = today.interKnotDaysLeft {
                            Text("Inter-Knot Pass · \(days)d")
                        }
                        if today.checkInSignedToday == true || claim == .claimed {
                            Label("Checked In", systemImage: "checkmark.seal").foregroundStyle(WatchColor.phosphor)
                        } else if case .failed(let message) = claim {
                            Button(message, action: checkIn).buttonStyle(.plain).foregroundStyle(WatchColor.amber)
                        } else if today.canClaimCheckIn, snapshot.uid != nil {
                            let sending = claim == .sending
                            Button(action: checkIn) {
                                HStack {
                                    Rectangle().frame(width: 1, height: 12)
                                    Spacer()
                                    Text(sending ? "Sending…" : "Check In").font(WatchType.action)
                                    Spacer()
                                    Rectangle().frame(width: 1, height: 12)
                                }
                                .padding(.horizontal, 12).frame(height: 40)
                                .foregroundStyle(sending ? WatchColor.text : WatchColor.ground)
                                .background(LinearGradient(colors: sending ? [WatchColor.muted, WatchColor.well] :
                                    [WatchColor.detail, WatchColor.text, WatchColor.steel, WatchColor.detail],
                                    startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: WatchRadius.well))
                            }.buttonStyle(.plain).disabled(sending)
                        }
                    }
                }
            } else { Text("Open Ridu on iPhone") }
        }.font(WatchType.caption).lineLimit(1).minimumScaleFactor(0.7)
            .onChange(of: snapshot.checkedInArt, initial: true) { _, data in
                decodedArt = data.map { ($0, Self.art($0)) }
            }
        #if RIDU_PAID_PASS
        .sheet(isPresented: $showingFinishes) {
            NavigationStack {
                ScrollView {
                    WatchFinishPicker(picked: $picked, unlocked: snapshot.finishesUnlocked == true)
                }
                .scrollIndicators(.hidden)
                .navigationTitle("Finishes")
            }
        }
        #endif
    }

    @ViewBuilder private func gauge(_ glance: BatteryGlance, @ViewBuilder content: () -> some View) -> some View {
        #if RIDU_PAID_PASS
        Button { showingFinishes = true } label: { content() }
            .buttonStyle(.plain).accessibilityLabel(glance.accessibilityLabel).accessibilityHint("Choose finish")
        #else
        content().accessibilityElement(children: .ignore).accessibilityLabel(glance.accessibilityLabel)
        #endif
    }

    static func art(_ data: Data, maxPixelSize: Int = artMaxPixelSize) -> CGImage? {
        let limit = max(1, maxPixelSize)
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else { return nil }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: limit,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
    }

    private func rituals(_ today: WatchStationSnapshot.Dailies) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(WatchStationSnapshot.Dailies.Ritual.allCases.enumerated()), id: \.offset) { i, ritual in
                let state = today.state(of: ritual)
                VStack(spacing: 3) {
                    Image(systemName: ["target", "ticket", "play.tv", "checkmark.seal"][i])
                        .foregroundStyle(state == .done ? WatchColor.phosphor : state == .unknown ? WatchColor.detail : WatchColor.amber)
                    Text(["\(today.engagementCurrent)", "Card", "Store", "Sign"][i])
                }.frame(maxWidth: .infinity)
            }
        }
    }
}

#if RIDU_PAID_PASS
struct WatchFinishPicker: View {
    @Binding var picked: WatchFinish
    let unlocked: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 4) {
            ForEach(WatchFinish.allCases, id: \.self) { finish in
                let locked = finish != .stock && !unlocked
                Button {
                    picked = finish
                    dismiss()
                } label: {
                    HStack {
                        Circle().fill(finish.tint).frame(width: 14, height: 14)
                        Text(finish.rawValue).font(WatchType.caption).lineLimit(1).minimumScaleFactor(0.65)
                        Spacer(minLength: 0)
                        if locked { Image(systemName: "lock") }
                        else if (unlocked ? picked : .stock) == finish {
                            Image(systemName: "checkmark").foregroundStyle(WatchColor.phosphor)
                        }
                    }.padding(.horizontal, 10).frame(height: 34)
                        .background(WatchColor.well, in: .rect(cornerRadius: WatchRadius.well))
                }.buttonStyle(.plain).disabled(locked)
            }
        }
    }
}
#endif
