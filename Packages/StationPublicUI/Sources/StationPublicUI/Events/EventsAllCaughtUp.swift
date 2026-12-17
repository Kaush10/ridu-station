import StationCore
import StationDesignKit
import SwiftUI

struct EventsAllCaughtUpSlab: View {
    let board: EventsBoard
    let now: Date
    let format: EventsFormat
    let companion: PublicCompanionState
    let remoteArt: Bool
    var onSelectNextUp: (EventsBoard.NextUpItem) -> Void
    var onShowClaimed: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var hasSticker: Bool {
        remoteArt && companion.stickerURL(for: .allCaughtUp) != nil
    }

    private var subtitle: String {
        let claimedPart = "\(board.claimed.count) of \(board.claimed.count) claimed"
        if !board.codes.waiting.isEmpty {
            let count = board.codes.waiting.count
            return "\(claimedPart) · \(count) new \(count == 1 ? "code" : "codes")"
        }
        return claimedPart
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Button(action: onShowClaimed) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 4) {
                        ForEach(0..<min(8, max(1, board.claimed.count)), id: \.self) { _ in
                            EventsClaimedLamp()
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("All caught up")
                            .publicText(EventsStyle.allClearTitle)
                        Text(subtitle)
                            .publicText(EventsStyle.allClearSubtitle)
                            .publicLineLimit(2)
                    }
                }
                .padding(.trailing, hasSticker ? 110 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows claimed events")

            if !board.nextUp.isEmpty {
                EventsHairline(color: EventsStyle.separator)
                VStack(alignment: .leading, spacing: 12) {
                    Text("NEXT UP")
                        .publicText(EventsStyle.nextUpKicker)
                    ForEach(board.nextUp) { item in
                        Button { onSelectNextUp(item) } label: {
                            let layout = typeSize.publicStacks
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
                            layout {
                                Text(item.title)
                                    .publicText(PublicType.rowTitle)
                                    .publicLineLimit()
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(whenLabel(for: item))
                                    .publicText(PublicType.detail)
                                    .publicLineLimit()
                                    .frame(minWidth: 96, alignment: typeSize.publicStacks ? .leading : .trailing)
                            }
                            .frame(minHeight: PublicMetric.tap)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(EdgeInsets(top: 20, leading: 18, bottom: 18, trailing: 18))
        .publicSurface(EventsStyle.caughtUpSlab)
        .overlay(alignment: .topTrailing) {
            RiduStrollStickerView(role: .allCaughtUp, size: 112, companion: companion, remoteArt: remoteArt)
                .offset(x: -8, y: -44)
        }
    }

    private func whenLabel(for item: EventsBoard.NextUpItem) -> String {
        if item.isTomorrowReset {
            if format.startOfDay(item.at) == format.startOfDay(now) {
                return "Today \(format.time(item.at))"
            }
            return "Tomorrow \(format.time(item.at))"
        }
        return format.weekdayDay(item.at)
    }
}
