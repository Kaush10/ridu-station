#if DEBUG
import Foundation
import StationCore
import StationDesignKit
import SwiftUI

enum OverhangLabMode: String, CaseIterable, Identifiable {
    case half, mid, full, reduceMotion, perf
    var id: Self { self }

    var label: String {
        switch self {
        case .half: "Half"
        case .mid: "Mid"
        case .full: "Full"
        case .reduceMotion: "RM"
        case .perf: "Perf"
        }
    }
}

enum OverhangLabBoss: String, CaseIterable, Identifiable {
    case pompey, butcher
    var id: Self { self }

    var art: URL? { PublicFixture.officialBossArtURLs[rawValue].flatMap(URL.init(string:)) }
    var crop: OverhangCrop { self == .pompey ? OverhangCrop() : OverhangCrop(scale: 0.84) }
    var tint: Color { Attribute.tint(self == .pompey ? .fire : .ice) }
    var name: String { self == .pompey ? "Pompey" : "Dead End Butcher" }
    var kicker: String { self == .pompey ? "DEADLY BOSS · ETHEREAL" : "NOTORIOUS · MECHANICAL" }
    var title: String { self == .pompey ? "CORRUPTED OVERLORD" : "NOTORIOUS HUNT" }
    var weaknesses: [Attribute] { self == .pompey ? [.fire, .electric, .physical] : [.ice, .ether, .physical] }
}

struct OverhangLabLaunch {
    var mode: OverhangLabMode = .half
    var boss: OverhangLabBoss = .pompey
    var staticPlate = false
    var autoScroll = false

    init() {}

    init(arguments: [String]) {
        func value(after flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        mode = value(after: "-overhangLab").flatMap(OverhangLabMode.init(rawValue:)) ?? .half
        boss = value(after: "-overhangBoss").flatMap(OverhangLabBoss.init(rawValue:)) ?? .pompey
        staticPlate = value(after: "-perfPlate") == "static"
        autoScroll = arguments.contains("-perfAutoScroll")
    }
}

enum OverhangLabStyle {
    static let hud = PublicTextStyle(11, .medium, tabular: true, maxScale: 1)
    static let hudWarn = PublicTextStyle(11, .bold, tabular: true, color: PublicColor.down, maxScale: 1)
    static let header = PublicTextStyle(28, .bold, tracking: -0.02)
    static let section = PublicTextStyle(11, .semibold, tracking: 0.12, color: PublicColor.faint)
    static let tileName = PublicTextStyle(13, .semibold)
    static let kicker = PublicTextStyle(11, .bold, tracking: 0.12, color: PublicColor.muted)
    static let title = PublicTextStyle(13, .semibold, tracking: 0.06, color: PublicColor.detail)
    static let name = PublicTextStyle(40, .heavy, tracking: -0.01)
    static let meta = PublicTextStyle(14, tabular: true, color: PublicColor.detail)
    static let chip = PublicTextStyle(13, .semibold)
    static let lcdLabel = PublicTextStyle(10, .semibold, tracking: 0.1, color: PublicColor.muted)
    static let lcdValue = PublicTextStyle(17, .bold, tabular: true, color: PublicColor.lcdInk)
    static let body = PublicTextStyle(15, color: PublicColor.detail)
}

struct OverhangLabPage: View {
    let boss: OverhangLabBoss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("This cycle").publicText(OverhangLabStyle.header)
                Text("DEADLY ASSAULT · 3 BOSSES").publicText(OverhangLabStyle.section)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 12) {
                    ForEach(Array(["pompey", "butcher", "typhon", "butcher", "typhon", "pompey"].enumerated()),
                            id: \.offset) { _, slug in
                        OverhangLabBossTile(slug: slug, lit: slug == boss.rawValue)
                    }
                }
            }
            .padding(EdgeInsets(top: 72, leading: PublicMetric.gutter, bottom: 24, trailing: PublicMetric.gutter))
        }
        .scrollIndicators(.hidden)
        .background(PublicColor.ground)
    }
}

private struct OverhangLabBossTile: View {
    let slug: String
    let lit: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PublicRemoteImage(PublicFixture.officialBossArtURLs[slug].flatMap(URL.init(string:)), fit: true)
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .background(PublicColor.recess, in: .rect(cornerRadius: PublicRadius.tile))
                .crtGlass(radius: PublicRadius.tile, depth: .tile)
            Text(slug.capitalized).publicText(OverhangLabStyle.tileName.colored(lit ? PublicColor.text : PublicColor.detail))
        }
    }
}

struct OverhangLabCard: View {
    static let stripTravel: CGFloat = 108

    let boss: OverhangLabBoss
    var onHeroMaxY: (CGFloat) -> Void = { _ in }
    @Environment(\.stationDock) private var dock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = StationOverhang.shown(dock, reduceMotion: reduceMotion)
        // The strip and the body move by offset, not layout: the hero's measured bottom sets the half detent.
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(boss.kicker).publicText(OverhangLabStyle.kicker)
                Text(boss.title).publicText(OverhangLabStyle.title)
                Text(boss.name).publicText(OverhangLabStyle.name).lineLimit(1).minimumScaleFactor(0.6)
                Text("Lv 70 · Trial 1 · Stun 12 s · 150%").publicText(OverhangLabStyle.meta)
                HStack(spacing: 6) {
                    ForEach(boss.weaknesses, id: \.self) { attribute in
                        HStack(spacing: 5) {
                            OfficialIcon(attribute, size: 16)
                            Text(attribute.rawValue).publicText(OverhangLabStyle.chip).lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .publicSurface(.drawerPill())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .topTrailing) { OverhangDockedArt(boss.art, crop: boss.crop) }
            OverhangLabStrip()
                .offset(y: Self.stripTravel * shown)
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .scrollView).maxY } action: { onHeroMaxY($0) }
        .stationHero()
        VStack(alignment: .leading, spacing: 10) {
            Text("NOTES").publicText(OverhangLabStyle.section)
            Text("Break the shield with Fire before the second phase; the stun window opens at 150%.")
                .publicText(OverhangLabStyle.body)
            Text("Shown only once the drawer is pulled to full height.").publicText(OverhangLabStyle.body)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.drawerGroup())
        .offset(y: Self.stripTravel * shown)
    }
}

private struct OverhangLabStrip: View {
    var body: some View {
        HStack(spacing: 6) {
            ForEach([("HP", "28,400"), ("ATK", "195"), ("DEF", "82"), ("DAZE", "6,200")], id: \.0) { label, value in
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).publicText(OverhangLabStyle.lcdLabel)
                    Text(value).publicText(OverhangLabStyle.lcdValue).lineLimit(1).minimumScaleFactor(0.7)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .publicSurface(.drawerTile(radius: PublicRadius.lcd))
            }
        }
    }
}

struct OverhangLabReadout: View {
    let overhang: StationOverhang
    let heroMaxY: CGFloat?
    let simulated: Bool
    let telemetryPath: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var originY: CGFloat = 0

    var body: some View {
        Color.clear
            .overlay(alignment: .topLeading) {
                if let top = overhang.sheetTop {
                    PublicColor.amber.frame(height: 1).offset(y: top - originY)
                }
            }
            .overlay(alignment: .top) { readout.padding(.top, 52) }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { originY = $0 }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var readout: some View {
        let card = heroMaxY.map { $0 + StationDrawerKind.heroPeekBottomPadding }
        let fits = card.map { $0 <= 542 } ?? true
        return VStack(alignment: .leading, spacing: 2) {
            if simulated { Text("SIMULATED p 0.5 · not a live sheet").publicText(OverhangLabStyle.hudWarn) }
            Text(String(format: "top %@ · h %@", number(overhang.sheetTop), number(overhang.sheetFrame?.height)))
            Text(String(format: "p %.3f · s %.3f · shown %.3f · presence %.2f", overhang.progress, overhang.dock,
                        StationOverhang.shown(overhang.dock, reduceMotion: reduceMotion), overhang.presence))
            Text(String(format: "hero maxY %@ · card %@ %@", number(heroMaxY), number(card), fits ? "≤ 542" : "> 542 !"))
            Text("reports \(overhang.reports) · land \(overhang.landAnimations) · landed \(overhang.landed.map(name) ?? "—")"
                 + " · settling \(overhang.settling.map(name) ?? "—")\(overhang.left ? " · left" : "")")
            Text("Reduce Motion \(reduceMotion ? "on" : "off (set it in Settings for the reduceMotion state)")")
            if let telemetryPath { Text(telemetryPath).lineLimit(1).truncationMode(.head) }
        }
        .publicText(OverhangLabStyle.hud)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(PublicColor.black.opacity(0.72), in: .rect(cornerRadius: PublicRadius.lcd))
        .padding(.horizontal, 12)
    }

    private func number(_ value: CGFloat?) -> String {
        value.map { String(format: "%.2f", $0) } ?? "—"
    }

    private func name(_ stop: StationOverhang.Stop) -> String {
        stop == .half ? "half" : "large"
    }
}

final class OverhangLabRecorder {
    struct Entry: Encodable {
        let t: Double
        let top: Double?
        let h: Double?
        let p: Double
        let s: Double
        let animated: Bool
        let selection: String?
        let landed: String?
        let presence: Double
        let left: Bool
    }

    let url = FileManager.default.temporaryDirectory.appending(path: "overhang-lab.json")
    private let start = Date()
    private var entries: [Entry] = []

    func record(_ next: StationOverhang, after previous: StationOverhang) {
        guard next.reports != previous.reports || next.landed != previous.landed else { return }
        let name: (StationOverhang.Stop) -> String = { $0 == .half ? "half" : "large" }
        entries.append(Entry(t: Date().timeIntervalSince(start), top: next.sheetTop.map(Double.init),
                             h: next.sheetFrame.map { Double($0.height) }, p: Double(next.progress), s: Double(next.dock),
                             animated: next.landAnimations > previous.landAnimations,
                             selection: next.settling.map(name), landed: next.landed.map(name),
                             presence: Double(next.presence), left: next.left))
        if entries.count % 30 == 0 || next.landAnimations > previous.landAnimations || next.landed != previous.landed {
            write()
        }
    }

    func write() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

struct OverhangLabSimulatedMid: View {
    static let measuredHalfHeight: CGFloat = 234.29
    static let measuredLargeHeight: CGFloat = 778
    static let measuredBottomInset: CGFloat = 34

    let boss: OverhangLabBoss
    @State private var window = CGSize.zero

    var body: some View {
        let state = Self.state(window: window)
        OverhangLabPage(boss: boss)
            .overlay {
                if let frame = state.sheetFrame {
                    VStack(alignment: .leading, spacing: 16) {
                        OverhangLabCard(boss: boss)
                    }
                    .padding(EdgeInsets(top: 22, leading: PublicMetric.gutter, bottom: 22, trailing: PublicMetric.gutter))
                    .frame(width: frame.width, height: frame.height, alignment: .topLeading)
                    .clipped()
                    .glassEffect(.regular, in: .rect(cornerRadius: PublicRadius.heroSlab))
                    .environment(\.stationSheetSurface, .glass)
                    .environment(\.stationDock, state.dock)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .offset(x: frame.minX, y: frame.minY)
                    .ignoresSafeArea()
                }
            }
            .overlay { OverhangArt(boss.art, tint: boss.tint, crop: boss.crop, overhang: state).ignoresSafeArea() }
            .overlay { OverhangLabReadout(overhang: state, heroMaxY: nil, simulated: true, telemetryPath: nil) }
            .background {
                Color.clear
                    .onGeometryChange(for: CGSize.self) { $0.frame(in: .global).size } action: { window = $0 }
                    .ignoresSafeArea()
            }
    }

    static func state(window: CGSize) -> StationOverhang {
        guard window.height > 0 else { return StationOverhang() }
        let bottom = window.height - measuredBottomInset
        let height = (measuredHalfHeight + measuredLargeHeight) / 2
        let frame = CGRect(x: 0, y: bottom - height, width: window.width, height: height)
        return StationOverhang(sheetFrame: frame, half: measuredHalfHeight, large: measuredLargeHeight)
    }
}
#endif
