import CoreGraphics
import StationCore
import StationDesignKit
import SwiftUI
import UniformTypeIdentifiers

nonisolated enum RenderedSharePNGError: Error {
    case renderFailed
    case encodeFailed
}

/// Renders a SwiftUI share card lazily on demand and encodes PNG bytes off `MainActor`.
nonisolated struct RenderedSharePNG: Transferable, Sendable {
    let render: @Sendable () async -> CGImage?

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            guard let cgImage = await item.render() else {
                throw RenderedSharePNGError.renderFailed
            }
            let data = await Task.detached(priority: .userInitiated) {
                PublicImageCache.pngData(from: cgImage)
            }.value
            guard let data else {
                throw RenderedSharePNGError.encodeFailed
            }
            return data
        }
    }
}

struct ShareSheet: View {
    let agent: AgentID
    @State private var slots = true
    @State private var region = true
    @State private var portraitArt: (url: URL, image: CGImage)?
    @Environment(PublicStation.self) private var station
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        PublicSheet("Share build", size: .full) {
            if let board = BuildBoard(station.inputs, agent: agent) {
                let resolvedPortrait: Image? = portraitArt.flatMap { loaded in
                    loaded.url == board.agent.art ? Image(decorative: loaded.image, scale: displayScale) : nil
                }
                let cardFooter = footer(board)
                let card = ShareCard(board: board, footer: cardFooter, slots: slots, portrait: resolvedPortrait)
                card.frame(width: ShareStyle.width).frame(maxWidth: .infinity)
                    .task(id: board.agent.art) { await prefetchPortrait(board.agent.art) }
                VStack(spacing: 0) {
                    Toggle(isOn: $slots) { Text("Slot breakdown").publicText(ShareStyle.toggle) }
                        .disabled(board.report == nil)
                        .frame(minHeight: 48)
                    ShareStyle.divider.frame(height: 1)
                    Toggle(isOn: $region) { Text("Server region").publicText(ShareStyle.toggle) }
                        .frame(minHeight: 48)
                }
                .tint(PublicColor.actionGreen)
                .padding(.horizontal, 14)
                .background(ShareStyle.group, in: .rect(cornerRadius: 22))
                ShareLink(item: shareItem(board: board, footer: cardFooter),
                          preview: SharePreview("\(board.agent.name) build")) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(EventsKeyStyle(kind: .lit, height: 52, label: PublicTextStyle(17, .semibold)))
            }
        }
    }

    private var portraitMaxPixels: Int {
        PublicImageCache.bucketedPixelSize(CGSize(width: ShareStyle.width, height: 300), scale: displayScale)
    }

    private func prefetchPortrait(_ url: URL?) async {
        guard let url else {
            portraitArt = nil
            return
        }
        if portraitArt?.url == url { return }
        if let cgImage = await PublicImageCache.shared.image(for: url, maxPixelSize: portraitMaxPixels), !Task.isCancelled {
            portraitArt = (url, cgImage)
        }
    }

    private func shareItem(board: BuildBoard, footer: (left: String, right: String?)) -> RenderedSharePNG {
        let showSlots = slots
        let scale = max(displayScale, 1)
        let maxPixels = portraitMaxPixels
        let cachedPortrait = portraitArt.flatMap { $0.url == board.agent.art ? $0.image : nil }
        let footerLeft = footer.left
        let footerRight = footer.right
        return RenderedSharePNG {
            let portraitCGImage: CGImage?
            if let cachedPortrait {
                portraitCGImage = cachedPortrait
            } else if let url = board.agent.art {
                portraitCGImage = await PublicImageCache.shared.image(for: url, maxPixelSize: maxPixels)
            } else {
                portraitCGImage = nil
            }
            return await MainActor.run {
                let image = portraitCGImage.map { Image(decorative: $0, scale: scale) }
                let card = ShareCard(board: board, footer: (footerLeft, footerRight), slots: showSlots, portrait: image)
                let renderer = ImageRenderer(content: card.frame(width: ShareStyle.width).padding(16)
                    .background(PublicColor.ground).environment(\.colorScheme, .dark))
                renderer.scale = scale
                return renderer.cgImage
            }
        }
    }

    private func footer(_ board: BuildBoard) -> (left: String, right: String?) {
        let inputs = station.inputs
        let level = inputs.account.role.map { "Inter-Knot Lv \($0.level)" }
        let place = region ? EventsFormat.regionName(inputs.region) : nil
        let left = [level, place].compactMap { $0 }.joined(separator: " · ")
        let read = board.agent.build?.readAt.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted,
                                                                        locale: EventsFormat.locale,
                                                                        timeZone: inputs.region.timeZone))
        return (left, read)
    }
}

struct ShareCard: View {
    let board: BuildBoard
    let footer: (left: String, right: String?)
    let slots: Bool
    var portrait: Image?

    var body: some View {
        let agent = board.agent
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                AgentsPortrait(name: agent.name, art: agent.art, attribute: agent.attribute, radius: 18, depth: .hero,
                               focus: UnitPoint(x: 0.6, y: 0.2), monogram: 120, image: portrait)
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: UnitPoint(x: 0.5, y: 0.55), endPoint: .bottom)
                    .clipShape(.rect(cornerRadius: 18))
                VStack(alignment: .leading, spacing: 2) {
                    ChromaticName(agent.name)
                    Text(ShareWords.detail(board)).publicText(ShareStyle.detail).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(14)
                if let rarity = AgentsStyle.rarity(agent.rarity) { RarityLine(rarity).clipShape(.rect(cornerRadius: 18)) }
            }
            .frame(height: 300)
            .overlay(alignment: .topLeading) { AgentsAttributeMark(attribute: agent.attribute, size: 16).padding(12) }
            if let report = board.report {
                HStack(alignment: .bottom) {
                    Text(report.tier.rawValue).publicText(ShareStyle.tier)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(BuildFormat.rolls(report.effectiveRolls)) / \(GradingFormat.whole(report.calibratedCeiling)) eff. rolls")
                            .publicText(ShareStyle.rolls)
                        Text("\(report.roleClass.displayName) ceiling · \(BuildFormat.precision(report.precision))")
                            .publicText(ShareStyle.precision)
                    }
                }
                .padding(.horizontal, 6)
                if slots {
                    HStack(spacing: 0) {
                        ForEach(report.slots, id: \.slot) { slot in
                            let weakest = slot.slot == report.weakestSlot.slot
                            VStack(spacing: 2) {
                                Text(weakest ? "\(slot.slot.rawValue) · +\(BuildFormat.rolls(slot.headroom))" : "\(slot.slot.rawValue)")
                                    .publicText(ShareStyle.slot.colored(weakest ? PublicColor.amber : PublicColor.muted))
                                Text(BuildFormat.rolls(slot.effectiveRolls))
                                    .publicText(ShareStyle.slotValue.colored(weakest ? PublicColor.amber : CompareStyle.trailing))
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(EdgeInsets(top: 10, leading: 4, bottom: 10, trailing: 4))
                    .background { HistoryStyle.well.equatable() }
                }
            } else {
                Text(ShareWords.ungraded(board.state)).publicText(ShareStyle.precision).padding(.horizontal, 6)
            }
            HStack {
                Text(footer.left)
                Spacer(minLength: 8)
                if let right = footer.right { Text(right) }
            }
            .publicText(ShareStyle.footer)
            .padding(.horizontal, 6)
        }
        .padding(EdgeInsets(top: 10, leading: 10, bottom: 14, trailing: 10))
        .background { ShareStyle.card.equatable() }
        .accessibilityElement(children: .combine)
    }
}

enum ShareWords {
    static func detail(_ board: BuildBoard) -> String {
        let agent = board.agent
        var parts = [agent.level > 0 ? "\(agent.level)" : nil, "M\(agent.mindscape)"]
        if let engine = board.engine { parts += [engine.name, "Refinement \(engine.refinement)"] }
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    static func ungraded(_ state: BuildBoard.State) -> String {
        switch state {
        case .unbuilt(let discs): discs == 0 ? "No discs equipped" : "\(discs) of 6 discs equipped"
        case .ungraded: "Ungraded · HoYoLAB rolls can't be counted"
        default: "Not graded"
        }
    }
}

enum ShareStyle {
    static let width: CGFloat = 330
    static let card = PublicSurface.slab(shape: .continuous(26))
    static let detail = PublicTextStyle(13, color: PublicColor.figureDim)
    static let tier = PublicTextStyle(34, .heavy, italic: true, maxScale: 1)
    static let rolls = PublicTextStyle(12, .semibold, tabular: true, maxScale: 1)
    static let precision = PublicTextStyle(12, color: PublicColor.detail, maxScale: 1)
    static let slot = PublicTextStyle(11, color: PublicColor.muted, maxScale: 1)
    static let slotValue = PublicTextStyle(14, .bold, expanded: true, tabular: true, maxScale: 1)
    static let footer = PublicTextStyle(12, color: PublicColor.muted, maxScale: 1)
    static let toggle = PublicTextStyle(16)
    static let group = Color(hex: 0x1C1C1E)
    static let divider = Color(rgba: 0xFFFFFF14)
}
