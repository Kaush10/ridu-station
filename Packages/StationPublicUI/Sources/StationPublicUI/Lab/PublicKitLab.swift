import StationDesignKit
import SwiftUI

/// Paper `1ALB-1`.
public struct PublicKitLab: View {
    @State private var showsSheet = false
    @State private var claimed = false
    @State private var pickedDay: String?

    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    links
                    lipLamps
                    crt
                    surfaces
                    bars
                    meters
                    lights
                    activity
                    timeline
                    wordmarks
                    polychrome
                }
                .padding(.horizontal, PublicMetric.gutter)
                .padding(.vertical, 20)
            }
            .background(PublicColor.ground)
            .navigationTitle("Public kit")
            .toolbarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { _ in PublicHeadLab() }
            .sheet(isPresented: $showsSheet) {
                PublicSheet("Tuesday, Dec 1") {
                    CellMeter(value: 182, capacity: 240)
                    Text("Seen from 9:12 AM. Nothing was watched before then, so those hours stay dark.")
                        .publicText(PublicType.detail)
                } action: {
                    Button("Share", systemImage: "square.and.arrow.up") {}
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var links: some View {
        HStack(spacing: 10) {
            NavigationLink(value: "head") { Text("Head demo") }
                .buttonStyle(.publicKey(.lit, fillsWidth: true))
            MetalKey("Sheet", fillsWidth: true) { showsSheet = true }
        }
    }

    private var lipLamps: some View {
        LabSection("Lip lamp · 100 × 4 on every root head · clone the 20 pt slot") {
            Grid(horizontalSpacing: 24, verticalSpacing: 14) {
                GridRow {
                    lip(.green, "Lit · green")
                    lip(.amber, "Lit · amber")
                }
                GridRow {
                    lip(.red, "Lit · red")
                    lip(.unlit, "Unlit · machined")
                }
            }
        }
    }

    private func lip(_ tone: LipTone, _ title: String) -> some View {
        VStack(spacing: 6) {
            LipLamp(tone: tone)
            Text(title).publicText(PublicType.muted)
        }
    }

    private var crt: some View {
        LabSection("CRT glass · every agent, event, banner and boss image") {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 16) {
                    AgentTile(name: "Yixuan", art: PublicKitSamples.tileArt, attribute: PublicKitSamples.tileAttribute, rarity: .s,
                              level: "60", mindscape: "M0", grade: "SSS", starred: true)
                    AgentTile(name: "Yixuan", art: nil, rarity: .a, level: "50", mindscape: "M2")
                }
                BannerCard(title: "Burning Night Into Day", detail: "Sunbringer · until Jan 8", art: PublicKitSamples.bannerArt,
                           rarity: .s, figure: "7", unit: "d")
                    .frame(width: 300)
                AgentHero(name: "Yixuan", art: PublicKitSamples.heroArt, badge: PublicKitSamples.heroBadge, tags: PublicKitSamples.heroTags)
                    .frame(width: 342)
            }
        }
    }

    private var surfaces: some View {
        LabSection("Surfaces · slab holds a well · metal key · one lit key per panel") {
            VStack(alignment: .leading, spacing: 20) {
                PublicSlab {
                    VStack(spacing: 12) {
                        PublicWell {
                            HStack {
                                Text("Dailies, then 16 runs").publicText(PublicTextStyle(14, color: PublicColor.detail))
                                Spacer()
                                PublicFigure("320", style: PublicType.figureLarge)
                            }
                        }
                        HStack(spacing: 10) {
                            MetalKey("Schedule", fillsWidth: true) {}
                            LitKey("Run now", fillsWidth: true) {}
                        }
                    }
                }
                HStack(spacing: 28) {
                    tick(.open, "Open")
                    tick(.pressed, "Pressed")
                    tick(.claimed, "Claimed")
                }
                HStack(spacing: 10) {
                    PublicTick(claimed: claimed, label: "All-New Program") { claimed.toggle() }
                    Text(claimed ? "Claimed · tap to clear" : "Tap to claim").publicText(PublicType.muted)
                }
            }
        }
    }

    private func tick(_ state: PublicTickState, _ title: String) -> some View {
        HStack(spacing: 10) {
            PublicTickFace(state)
            Text(title).publicText(PublicType.muted)
        }
    }

    private var bars: some View {
        LabSection("Bars and figures · on the slab, never in a black pill") {
            PublicSlab(padding: EdgeInsets(top: 18, leading: 20, bottom: 18, trailing: 20)) {
                VStack(alignment: .leading, spacing: 18) {
                    barRow("Notorious Hunt", "3 free a week", figure: PublicFigure("3", unit: " of 3")) {
                        PublicSegments(lit: 3, of: 3)
                    }
                    barRow("Ridu Weekly", "Resets Mon 4:00 AM", figure: PublicFigure("700", unit: " /1.3k")) {
                        PublicBar(0.54)
                    }
                    barRow("Blazing Laurel", "148 worst · 75/25",
                           figure: PublicFigure("68", unit: "%", unitStyle: PublicTextStyle(13, .medium, expanded: true), color: PublicColor.amber)) {
                        PublicBar(0.68, tone: .amber)
                    }
                    HStack(spacing: 22) {
                        PublicDelta("+2,140", .up)
                        PublicDelta("−4.2", .down)
                        PublicGrade("SSS")
                    }
                    .padding(.top, 4)
                    HStack(spacing: 22) {
                        rarity(.s, "S #FFB400")
                        rarity(.a, "A #C86BFF")
                    }
                }
            }
        }
    }

    private func barRow<Meter: View>(_ title: String, _ detail: String, figure: PublicFigure,
                                     @ViewBuilder meter: () -> Meter) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).publicText(PublicType.rowTitle)
                Text(detail).publicText(PublicType.detail)
            }
            .frame(width: 136, alignment: .leading)
            meter()
            figure.frame(width: 64, alignment: .trailing)
        }
    }

    private func rarity(_ rarity: PublicRarity, _ title: String) -> some View {
        HStack(spacing: 8) {
            RarityLine(rarity).frame(width: 28)
            Text(title).publicText(PublicType.muted).lineLimit(1)
        }
    }

    private var meters: some View {
        LabSection("Cell meter · 16 cells · capped turns every cell red") {
            VStack(alignment: .leading, spacing: 12) {
                CellMeter(value: 182, capacity: 240)
                CellMeter(value: 240, capacity: 240)
                CellMeter(value: 0, capacity: 240)
            }
        }
    }

    private var lights: some View {
        LabSection("Bulbs · wired dailies · activity lamps") {
            VStack(alignment: .leading, spacing: 16) {
                PublicBulbs(PublicKitSamples.bulbs)
                PublicBulbs(PublicKitSamples.bulbs.map { PublicBulb($0.name, lit: true) })
                HStack(spacing: 18) {
                    lamp(.done, "Done")
                    lamp(.coreDone, "Core done")
                    lamp(.off, "Off")
                }
            }
        }
    }

    private func lamp(_ state: ActivityLampState, _ title: String) -> some View {
        HStack(spacing: 8) {
            ActivityLamp(state)
            Text(title).publicText(PublicType.muted)
        }
    }

    private var activity: some View {
        LabSection("Play activity · strip in the medium head · calendar in the expanded head") {
            VStack(alignment: .leading, spacing: 14) {
                ActivityGrid(months: PublicKitSamples.activity(weeks: 18, style: .strip), selection: pickedDay) { pickedDay = $0.id }
                ActivityGrid(months: PublicKitSamples.activity(weeks: 27, style: .calendar), style: .calendar, selection: pickedDay) { pickedDay = $0.id }
                ActivityLegend()
            }
        }
    }

    private var timeline: some View {
        LabSection("Playhead · the events timeline") {
            PlayheadStrip(lanes: PublicKitSamples.timelineLanes, domain: PublicKitSamples.timelineDomain,
                          now: PublicKitSamples.timelineNow, ticks: PublicKitSamples.timelineTicks)
        }
    }

    private var wordmarks: some View {
        LabSection("Brush wordmarks · 31 pt · centred in the open head's bar") {
            HStack(spacing: 32) {
                BrushWordmark(.today)
                BrushWordmark(.events)
            }
        }
    }

    private var polychrome: some View {
        LabSection("Polychrome · drawn here, never the game icon · 16 to 44 pt") {
            HStack(spacing: 20) {
                ForEach([16, 18, 24, 44] as [CGFloat], id: \.self) { side in
                    PolychromeGlyph().frame(width: side, height: side)
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    PolychromeGlyph().frame(width: 18, height: 18)
                    PublicFigure("1,600", style: PublicType.figureCard)
                }
            }
            .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
            .publicSurface(.slab())
        }
    }
}

struct LabSection<Content: View>: View {
    private let title: String
    private let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title.uppercased()).publicText(PublicType.kicker)
            content
        }
    }
}
