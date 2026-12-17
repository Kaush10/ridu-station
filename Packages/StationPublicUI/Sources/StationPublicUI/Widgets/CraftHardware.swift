#if os(iOS)
import StationCore
import StationDesignKit
import SwiftUI

#if RIDU_PAID_PASS
struct CraftRow<Trailing: View>: View {
    let symbol: String
    let title: String
    var detail: String?
    var collection: StationCollection?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if collection == .icons, let icon = StationIcon.collection.dropFirst().first {
                    StationIconArt(icon: icon, side: 36, dark: false)
                } else if collection == .finishes {
                    ZStack {
                        Circle().stroke(PublicColor.lcdInk, lineWidth: 1.5)
                        Text("184").dial(10, .bold)
                    }.frame(width: 25, height: 25)
                } else if collection == .frames {
                    ChargeRail(180, max: 240, tint: PublicColor.lcdInk).frame(width: 21, height: 4)
                        .padding(3).frame(height: 19).background(PublicColor.black, in: .rect(cornerRadius: 4))
                } else { Image(systemName: symbol).dial(16, .medium, PublicColor.figureDim) }
            }.frame(width: 36, height: 36).publicSurface(.chrome(.graphite, shape: .rounded(9)))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).publicText(PublicTextStyle(16, .medium))
                if let detail { Text(detail).publicText(PublicType.detail) }
            }
            Spacer(minLength: 0)
            trailing
        }.frame(minHeight: 60).contentShape(Rectangle())
    }
}

struct CraftTicket: View {
    var title = "Craft Pass"
    var detail = "All four collections / Lifetime"
    var code = "ALL"
    var active = false
    private let ink = PublicColor.chromePolishedInk

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    HStack(spacing: 1) {
                        ForEach(0..<8, id: \.self) { _ in Rectangle().fill(PublicColor.destructive).frame(width: 3, height: 13) }
                    }
                    Text("RIDU STATION").dial(11, .heavy, ink).tracking(1.5)
                }
                Text(title).dial(title == "Craft Pass" ? 38 : 29, .bold, ink).tracking(-1.5)
                Text(detail).dial(14, .semibold, ink)
            }.padding(.leading, 18).frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 6) {
                ForEach(0..<18, id: \.self) { _ in Rectangle().fill(ink.opacity(0.5)).frame(width: 1, height: 4) }
            }.clipped()
            VStack(spacing: 9) {
                if active {
                    Image(systemName: "checkmark.circle").dial(52, .regular, PublicColor.onLit)
                } else {
                    HStack(spacing: 2) {
                        ForEach(0..<15, id: \.self) { i in
                            Rectangle().fill(ink).frame(width: i % 4 == 0 ? 3 : 1)
                        }
                    }.frame(height: 62)
                }
                Text(active ? "ACTIVE" : code).dial(12, .heavy, ink).tracking(1.5)
            }.frame(width: 82)
        }
        .frame(height: title == "Craft Pass" ? 148 : 116)
        .background {
            LinearGradient(colors: [PublicColor.verifyDetail, PublicColor.aluminum, PublicColor.white,
                                    PublicColor.verifyDetail, PublicColor.white, PublicColor.aluminum, PublicColor.faint],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { context, size in
                var brush = Path()
                for y in stride(from: CGFloat.zero, through: size.height, by: 1.6) {
                    brush.move(to: CGPoint(x: 0, y: y))
                    brush.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(brush, with: .color(ink.opacity(0.14)), lineWidth: 0.4)
            }
        }
        .clipShape(TicketOutline(), style: FillStyle(eoFill: true))
        .accessibilityElement(children: .combine)
    }
}

nonisolated private struct TicketOutline: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: rect, cornerRadius: 18)
        for y in [rect.minY, rect.maxY] {
            path.addEllipse(in: CGRect(x: rect.maxX - 89, y: y - 7, width: 14, height: 14))
        }
        return path
    }
}
#endif

struct CropSlider: View {
    @Binding var zoom: Double
    var body: some View {
        HStack {
            Image(systemName: "photo").imageScale(.small)
            GeometryReader { geo in
                let length = max(1, geo.size.width - 24)
                let position = length * (zoom - 1) / 2
                ZStack(alignment: .leading) {
                    Capsule().fill(PublicColor.dimMetal).frame(height: 5)
                    Capsule().fill(PublicColor.aluminum).frame(width: position + 12, height: 5)
                    Circle().fill(PublicColor.aluminum).frame(width: 24, height: 24)
                        .publicSurface(.chrome(.polished, shape: .rounded(12))).offset(x: position)
                }.frame(height: 38).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        zoom = 1 + min(2, max(0, (value.location.x - 12) / length * 2))
                    })
            }.frame(height: 38)
            Image(systemName: "photo")
        }.padding(.horizontal, 6).foregroundStyle(PublicColor.aluminum)
            .accessibilityElement(children: .ignore).accessibilityLabel("Zoom")
            .accessibilityAdjustableAction { direction in
                zoom = max(1, min(3, zoom + (direction == .increment ? 0.1 : -0.1)))
            }
    }
}
#endif
