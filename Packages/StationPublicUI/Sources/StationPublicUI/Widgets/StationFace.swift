import StationCore
import StationDesignKit
import SwiftUI

public enum PublicWidgetSize: String, CaseIterable, Sendable {
    case small = "Small", medium = "Medium", large = "Large"
    case circular = "Circular", rectangular = "Rectangular", inline = "Inline"

    public var canvas: CGSize {
        switch self {
        case .small: CGSize(width: 170, height: 170)
        case .medium: CGSize(width: 364, height: 170)
        case .large: CGSize(width: 364, height: 382)
        case .circular: CGSize(width: 64, height: 64)
        case .rectangular: CGSize(width: 158, height: 68)
        case .inline: CGSize(width: 230, height: 24)
        }
    }

    /// Bounded decoded pixel edge for WidgetKit's 30 MB jetsam budget (0 when the family draws no backdrop).
    nonisolated public var backdropMaxPixelSize: Int {
        switch self {
        case .small: 480
        case .medium, .large: 680
        case .circular, .rectangular, .inline: 0
        }
    }
}

extension View {
    func dial(_ size: CGFloat, _ weight: Font.Weight = .medium, _ ink: Color = PublicColor.text) -> some View {
        self.font(SystemTypography().font(.text(size, weight))).foregroundStyle(ink)
            .lineLimit(1).minimumScaleFactor(0.74)
    }
}

public struct ChargeRail: View {
    let value: Int
    let max: Int
    let tint: Color
    let count: Int

    public init(_ value: Int, max: Int, tint: Color, count: Int = 4) {
        self.value = value
        self.max = max
        self.tint = tint
        self.count = count
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { index in
                GeometryReader { geo in
                    let level = CGFloat(value * count) / CGFloat(Swift.max(max, 1)) - CGFloat(index)
                    Rectangle().fill(PublicColor.white.opacity(0.16)).overlay(alignment: .leading) {
                        Rectangle().fill(tint).frame(width: geo.size.width * min(1, Swift.max(0, level)))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

public struct PublicWidgetFaceView: View {
    let kind: PublicWidgetKind
    let face: PublicWidgetFace
    let size: PublicWidgetSize
    let preset: StationPreset?
    let image: CGImage?
    let monochrome: Bool
    let liveClock: Bool

    public init(kind: PublicWidgetKind, face: PublicWidgetFace, size: PublicWidgetSize,
                preset: StationPreset? = nil, image: CGImage? = nil, monochrome: Bool = false, liveClock: Bool = false) {
        self.kind = kind
        self.face = face
        self.size = size
        self.preset = preset
        self.image = image
        self.monochrome = monochrome
        self.liveClock = liveClock
    }

    var bonus: PublicWidgetFace.DoubleDrop? { preset?.bonus == false ? nil : face.doubleDrop }
    var small: Bool { size == .small }
    var large: Bool { size == .large }
    var hasArt: Bool {
        image != nil && Self.showsArt(preset: preset, face: face)
    }

    nonisolated public static func showsArt(preset: StationPreset?, face: PublicWidgetFace) -> Bool {
        guard let preset, preset.frame != .stock, preset.art != .hardware else { return false }
        if preset.art != .boss { return true }
        guard !preset.maskAll, let assault = face.results?.assault else { return false }
        guard let name = assault.runs?.first?.name else { return false }
        return assault.closes > face.date && name == preset.bossName && preset.bossCycle == assault.cycleID
    }
    var color: Color {
        if face.battery.isEstimate { return PublicColor.figureDim }
        return face.battery.isCapped ? PublicColor.sidebarCobalt : PublicColor.lcdInk
    }
    var eta: String {
        if face.battery.isCapped { return "Capped" }
        return face.battery.fullAt.map { "Full at " + time($0) } ?? "Sign in"
    }
    var units: String { "\(face.battery.current ?? 0)/\(face.battery.max)" }
    func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
    func left(_ target: Date) -> String { Self.remaining(target, at: face.date) }

    nonisolated public static func remaining(_ target: Date, at date: Date) -> String {
        let minutes = max(0, Int(ceil(target.timeIntervalSince(date) / 60)))
        if minutes >= 1440 { return "\(minutes / 1440)d \(minutes / 60 % 24)h" }
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }

    public var body: some View {
        if [.inline, .rectangular, .circular].contains(size) {
            accessory
        } else {
            GeometryReader { geo in
                let canvas = size.canvas
                let sx = geo.size.width / canvas.width
                let sy = geo.size.height / canvas.height
                ZStack {
                    WidgetHousing(frame: preset?.frame ?? .stock, graphite: preset?.graphite == true) {
                        if let image, hasArt, let preset {
                            WidgetBackdrop(image: image, preset: preset, large: large)
                        }
                    }
                    if face.proxy == nil || (kind == .station && face.battery.current == nil) {
                        guest
                    } else if kind == .station {
                        station
                    } else {
                        endgame
                    }
                }
                .frame(width: canvas.width, height: canvas.height)
                .clipShape(.rect(cornerRadius: 25))
                .scaleEffect(x: sx, y: sy, anchor: .topLeading)
            }
            .privacySensitive()
        }
    }

    private var guest: some View {
        VStack(alignment: .leading, spacing: 10) {
            if kind == .endgame && !small {
                Text("GUEST").dial(11, .bold, PublicColor.figureDim).tracking(1.5)
                Divider()
            }
            Image(systemName: "person.crop.circle").dial(22)
            Text(kind == .station ? "Sign in" : "Link a Proxy").dial(23, .bold)
            Text(kind == .station ? "Open Ridu on iPhone" : "Sign in to see your scores and ranks.")
                .dial(14, .medium, PublicColor.figureDim).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(24)
    }

    private var station: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 0) {
                battery
                Spacer(minLength: 0)
                if size == .medium {
                    if !hasArt { Divider().padding(.vertical, 4); Spacer(minLength: 7) }
                    rituals
                }
            }
            .frame(height: large ? 138 : (bonus != nil && !small ? 109 : 126))
            if large {
                HStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { index in
                        VStack(spacing: 6) {
                            glyph(index, size: 18)
                            Text(["Engage", "Scratch", "Store", "Check-In"][index]).dial(13, .medium, PublicColor.figureDim)
                            Text(status(index)).dial(14, .semibold, lamp(index))
                        }.frame(maxWidth: .infinity)
                    }
                }.padding(.vertical, 13)
                Divider().overlay(PublicColor.white.opacity(0.12))
                if let bonus { bonusLine(bonus) }
                else { info("clock", "Daily reset", time(face.dailies.resetsAt)) }
                if let days = face.passDays { info("ticket", "Inter-Knot Pass", "\(days)d left") }
                let weekly = preset?.weekly ?? .ridu
                let key: PublicWidgetFace.WeeklyRow.Kind = weekly == .ridu ? .ridu : weekly == .hunt ? .notoriousHunt : .lostVoid
                if let row = face.weekly.rows.first(where: { $0.kind == key }) {
                    info("target", weekly.rawValue, "\(row.current.formatted())/\(row.max.formatted())")
                }
                Spacer(minLength: 0)
            } else if !small, let bonus {
                bonusLine(bonus).frame(height: 24)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, large ? 7 : 0)
    }

    func info(_ symbol: String, _ title: String, _ value: String, tint: Color = PublicColor.text) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 18)
            Text(title)
            Spacer(minLength: 0)
            Text(value)
        }.dial(15, .medium, tint).frame(height: large ? 40 : 24)
    }

    private var battery: some View {
        VStack(alignment: .leading, spacing: small ? 5 : 7) {
            Label(face.battery.isEstimate ? "ESTIMATE" : "BATTERY", systemImage: "bolt.fill")
                .labelStyle(StationGlyphLabel()).dial(10, .bold, color).tracking(1.5)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text("\(face.battery.current ?? 0)").dial(small ? 46 : 52, .bold).tracking(-2.4)
                Text("/\(face.battery.max)").dial(14, .medium, PublicColor.figureDim)
            }
            .frame(height: small ? 45 : 52)
            ChargeRail(face.battery.current ?? 0, max: face.battery.max, tint: color).frame(width: 120, height: 6)
            Text(eta).dial(15, .semibold, face.battery.isCapped ? color : PublicColor.text)
            if face.battery.isCapped, let reserve = face.reserve, preset?.reserve != false {
                Text("Reserve +\(reserve) est.").dial(14, .medium, color)
            } else if face.battery.isEstimate, let date = face.readAt {
                Text("Read \(time(date))").dial(13, .medium, PublicColor.figureDim)
            } else if small {
                if let bonus {
                    Label("2× · \(left(bonus.ends))", systemImage: "cup.and.saucer").dial(14, .bold, PublicColor.bonus)
                } else {
                    HStack(spacing: 15) {
                        ForEach(0..<4, id: \.self) { glyph($0, size: 14) }
                    }
                }
            }
        }
        .frame(width: small ? 126 : 139, alignment: .leading)
    }

    func bonusLine(_ bonus: PublicWidgetFace.DoubleDrop) -> some View {
        info("cup.and.saucer", "2× " + bonus.name, left(bonus.ends) + " left", tint: PublicColor.bonus)
    }

    private var rituals: some View {
        VStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { i in
                HStack(spacing: 7) {
                    glyph(i, size: 14)
                    Text(hasArt ? (i == 0 ? status(0) : ["", "Scratch", "Store", "Check-In"][i]) : ["Engagement", "Scratch Card", "Video Store", "Check-In"][i])
                        .dial(14)
                    Spacer(minLength: 0)
                    if hasArt { Circle().fill(lamp(i)).frame(width: 6, height: 6) }
                    else { Text(i == 0 && face.engagement != nil ? String(face.engagement?.current ?? 0) : status(i))
                            .dial(14, .semibold, lamp(i)) }
                }.frame(maxHeight: .infinity)
            }
        }.frame(width: hasArt ? 100 : 164)
    }

    func lamp(_ index: Int) -> Color {
        !face.dailies.isKnown ? PublicColor.detail : face.dailies.bulbs[index].done ? PublicColor.lcdInk : PublicColor.amber
    }

    func status(_ index: Int) -> String {
        guard face.dailies.isKnown else { return "—" }
        if index == 0, let meter = face.engagement { return "\(meter.current)/\(meter.max)" }
        if face.dailies.bulbs[index].done { return index == 2 ? "Open" : "Done" }
        return index == 3 ? "Due" : index == 2 ? "Closed" : "Open"
    }

    func glyph(_ index: Int, size: CGFloat) -> some View {
        Image(systemName: ["target", "ticket", "play.tv", "checkmark.seal"][index])
            .dial(size, .medium, lamp(index)).frame(width: size + 2)
            .accessibilityLabel("\(face.dailies.bulbs[index].name), \(status(index))")
    }
}

struct StationGlyphLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title }
    }
}
