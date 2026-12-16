import StationPublicUI
import StationDesignKit
import SwiftUI

public struct PublicDailyWeeklyWidgetView: View {
    let face: PublicWidgetFace
    let size: PublicWidgetSize

    public init(face: PublicWidgetFace, size: PublicWidgetSize) {
        self.face = face
        self.size = size
    }

    private var format: PublicWidgetFormat { PublicWidgetFormat() }
    private var dailies: PublicWidgetFace.Dailies { face.dailies }
    private var weekly: PublicWidgetFace.Weekly { face.weekly }

    public var body: some View {
        Group {
            if size == .medium { medium } else { small }
        }
        .widgetSlab(size)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("DAILIES").publicText(WidgetType.kicker)
                Spacer()
                Text(dailies.isKnown ? "\(dailies.done) of \(dailies.bulbs.count)" : "—").publicText(WidgetType.count)
            }
            WidgetBulbList(bulbs: dailies.bulbs, spacing: 8).padding(.top, 10)
            Spacer(minLength: 6)
            HStack {
                Text(weekly.isKnown ? "Weekly \(weekly.done) of \(weekly.rows.count)" : "Weekly")
                    .publicText(WidgetType.rowTitle)
                Spacer()
                Text(PublicWidgetFormat.span(weekly.resetsAt.timeIntervalSince(face.date))).publicText(WidgetType.quiet)
            }
        }
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text("DAILIES").publicText(WidgetType.kicker)
                WidgetBulbList(bulbs: dailies.bulbs).padding(.top, 11)
                Spacer(minLength: 6)
                Text("Resets \(format.time(dailies.resetsAt))").publicText(WidgetType.quiet).lineLimit(1)
            }
            .frame(width: 112, alignment: .leading)
            WidgetHairline()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("THIS WEEK").publicText(WidgetType.kicker)
                    Spacer()
                    Text("\(format.weekday(weekly.resetsAt)) · \(PublicWidgetFormat.span(weekly.resetsAt.timeIntervalSince(face.date)))")
                        .publicText(WidgetType.quiet)
                }
                if weekly.isKnown {
                    ForEach(weekly.rows, id: \.kind) {
                        Spacer(minLength: 6)
                        row($0)
                    }
                } else {
                    Spacer(minLength: 6)
                    Text(face.proxy == nil ? "Link a proxy in the app" : "Sign in with HoYoLAB").publicText(WidgetType.line)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func row(_ row: PublicWidgetFace.WeeklyRow) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(title(of: row.kind)).publicText(WidgetType.rowTitle)
                Spacer()
                Text("\(Text(PublicWidgetFormat.number(row.current))) \(Text("of \(PublicWidgetFormat.number(row.max))").foregroundStyle(PublicColor.muted).fontWeight(.medium))")
                    .publicText(WidgetType.rowValue)
            }
            switch row.kind {
            case .ridu: WidgetSilverBar(fraction: Double(row.current) / Double(max(1, row.max)))
            case .notoriousHunt, .lostVoid: WidgetSegments(lit: row.current, total: row.max)
            }
        }
    }

    private func title(of kind: PublicWidgetFace.WeeklyRow.Kind) -> String {
        switch kind {
        case .notoriousHunt: "Notorious Hunt"
        case .ridu: "Ridu Weekly"
        case .lostVoid: "Lost Void bounty"
        }
    }
}
