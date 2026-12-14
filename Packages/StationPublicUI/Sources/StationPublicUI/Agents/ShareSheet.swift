import CoreGraphics
import StationCore
import StationDesignKit
import SwiftUI

struct ShareSheet: View {
    let agent: AgentID
    @State private var slots = true
    @State private var region = true
    @State private var portraitArt: (url: URL, image: CGImage)?
    @State private var engineArt: (url: URL, image: CGImage)?
    @State private var attributeArt: (url: URL, image: CGImage)?
    @State private var rendered: (key: RenderKey, image: CGImage?)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PublicStation.self) private var station
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let board = BuildBoard(station.inputs, agent: agent)
        let reading = board?.build == nil && (station.inputs.readingRoster || station.inputs.readingBuild(agent))
        let key = reading ? nil : board.map { RenderKey(board: $0, footer: footer($0), slots: slots, scale: displayScale) }
        let result = rendered?.key == key ? rendered : nil
        StationDrawer(.workspace, spacing: 12) {
            AgentSheetKicker(text: "Share build · \(board?.agent.name ?? "Agent") · Live preview")
            if let key {
                let board = key.board
                card(key)
                    .frame(maxWidth: ShareStyle.width)
                    .frame(maxWidth: .infinity)
                VStack(spacing: 0) {
                    shareOption("Slot breakdown", detail: "Six slot scores under the grade", isOn: $slots)
                        .disabled(board.report == nil)
                    StationHairline()
                    shareOption("Server region", detail: "Shows \(EventsFormat.regionName(station.inputs.region)) in the footer", isOn: $region)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .publicSurface(.well(radius: 20))
            } else if reading {
                AgentReadingRow(label: "Reading build")
            } else {
                Text("This build is unavailable.").publicText(BuildStyle.body)
            }
        } footer: {
            if let board, key != nil {
                Group {
                    if let ready = result?.image {
                        ShareLink(item: RenderedSharePNG { ready }, preview: SharePreview("\(board.agent.name) build")) {
                            ShareImageLabel()
                        }
                        .buttonStyle(PublicChromePressStyle())
                    } else if result != nil {
                        Button("Couldn’t prepare image · Retry") { rendered = nil }
                            .buttonStyle(.publicKey(.metal, fillsWidth: true))
                    } else {
                        HStack(spacing: 8) {
                            PublicLoadingIndicator("Preparing image").tint(PublicColor.chromePolishedInk)
                            Text("Preparing image…").publicText(ShareStyle.toggle, color: PublicColor.chromePolishedInk)
                        }
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .publicSurface(ShareStyle.key)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Preparing image")
                    }
                }
                .padding(.horizontal, PublicMetric.gutter)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
        }
        .task(id: result == nil ? key : nil) {
            guard let key, result == nil else { return }
            await render(key)
        }
    }

    private func shareOption(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Button {
            withAnimation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion)) {
                isOn.wrappedValue.toggle()
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).publicText(ShareStyle.toggle)
                    Text(detail).publicText(BuildStyle.small)
                }
                Spacer(minLength: 8)
                Capsule()
                    .fill(isOn.wrappedValue ? ShareStyle.switchOn : PublicColor.lampOff)
                    .overlay(alignment: isOn.wrappedValue ? .trailing : .leading) {
                        Color.clear.frame(width: 27, height: 27)
                            .publicSurface(ShareStyle.switchThumb)
                            .padding(2)
                    }
                    .frame(width: 51, height: 31)
            }
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(AgentsPressStyle())
        .sensoryFeedback(PublicHaptics.selection, trigger: isOn.wrappedValue)
        .accessibilityValue(isOn.wrappedValue ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }

    private struct RenderKey: Equatable {
        let board: BuildBoard
        let footer: ShareCardFooter
        let slots: Bool
        let scale: CGFloat
    }

    private func render(_ key: RenderKey) async {
        let board = key.board
        if let url = board.agent.art, url != portraitArt?.url {
            let pixels = PublicImageCache.bucketedPixelSize(CGSize(width: ShareStyle.width, height: 248), scale: key.scale)
            let image = await PublicImageCache.shared.image(for: url, maxPixelSize: pixels)
            guard !Task.isCancelled else { return }
            portraitArt = image.map { (url, $0) }
        }
        if let url = board.engine?.art, url != engineArt?.url {
            let pixels = PublicImageCache.bucketedPixelSize(CGSize(width: 22, height: 22), scale: key.scale)
            let image = await PublicImageCache.shared.image(for: url, maxPixelSize: pixels)
            guard !Task.isCancelled else { return }
            engineArt = image.map { (url, $0) }
        }
        if let url = attributeURL(board), url != attributeArt?.url {
            let pixels = PublicImageCache.bucketedPixelSize(CGSize(width: 14, height: 14), scale: key.scale)
            let image = await PublicImageCache.shared.image(for: url, maxPixelSize: pixels)
            guard !Task.isCancelled else { return }
            attributeArt = image.map { (url, $0) }
        }
        guard !Task.isCancelled else { return }
        let image = RenderedSharePNG.renderCard(card(key).frame(width: ShareStyle.width), scale: max(key.scale, 1))
        rendered = (key, image)
    }

    private func attributeURL(_ board: BuildBoard) -> URL? {
        board.agent.attribute.flatMap { CodexArtwork.icon(for: $0, subAttribute: board.agent.subAttribute) }
    }

    private func card(_ key: RenderKey) -> ShareCard {
        ShareCard(board: key.board, footer: key.footer, slots: key.slots,
                  portrait: portraitArt.flatMap { $0.url == key.board.agent.art ? $0.image : nil },
                  engineImage: engineArt.flatMap { $0.url == key.board.engine?.art ? $0.image : nil },
                  attributeImage: attributeArt.flatMap { $0.url == attributeURL(key.board) ? $0.image : nil })
    }

    private func footer(_ board: BuildBoard) -> ShareCardFooter {
        let inputs = station.inputs
        let level = inputs.account.role.map { "Inter-Knot Lv \($0.level)" }
        let place = region ? EventsFormat.regionName(inputs.region) : nil
        let left = [level, place].compactMap { $0 }.joined(separator: " · ")
        let read = board.agent.build?.readAt.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted,
                                                                        locale: EventsFormat.locale,
                                                                        timeZone: inputs.region.timeZone))
        return ShareCardFooter(left: left, right: read.map { "Read \($0)" })
    }
}

struct ShareCardFooter: Equatable {
    let left: String
    let right: String?
}

struct ShareCard: View {
    let board: BuildBoard
    let footer: ShareCardFooter
    let slots: Bool
    var portrait: CGImage?
    var engineImage: CGImage?
    var attributeImage: CGImage?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let agent = board.agent
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                AgentsPortrait(name: agent.name, art: agent.art, attribute: agent.attribute, radius: 18, depth: .hero,
                               focus: UnitPoint(x: 0.6, y: 0.2), monogram: 88,
                               image: portrait.map { Image(decorative: $0, scale: displayScale) },
                               imageSize: portrait.map { CGSize(width: $0.width, height: $0.height) },
                               framing: AgentArtFraming(agent.face, role: .hero))
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: UnitPoint(x: 0.5, y: 0.55), endPoint: .bottom)
                    .clipShape(.rect(cornerRadius: 18))
                VStack(alignment: .leading, spacing: 5) {
                    StationDisplayHeading(agent.name)
                    HStack(spacing: 5) {
                        if let attributeImage {
                            Image(decorative: attributeImage, scale: displayScale).resizable().scaledToFit()
                                .frame(width: 14, height: 14)
                        }
                        Text([board.attributeName, agent.specialty?.rawValue].compactMap { $0 }.joined(separator: " · "))
                    }
                    .publicText(ShareStyle.identity)
                }
                .padding(14)
            }
            .frame(height: 248)
            .clipShape(.rect(cornerRadius: PublicRadius.banner))
            .overlay(alignment: .topLeading) {
                if let rarity = agent.rarity {
                    Text(rarity.rawValue).publicText(PublicTextStyle(15, .heavy, italic: true, color: PublicColor.onLit))
                        .frame(width: 24, height: 24)
                        .background(rarity == .s ? PublicColor.rankS : PublicColor.rankA, in: .rect(cornerRadius: 5))
                        .padding(10)
                }
            }
            HStack(spacing: 6) {
                if let engineImage {
                    Image(decorative: engineImage, scale: displayScale).resizable().scaledToFit()
                        .frame(width: 22, height: 22)
                        .clipShape(.circle)
                }
                Text(ShareWords.detail(board)).publicText(ShareStyle.precision)
                    .lineLimit(1).minimumScaleFactor(0.72)
            }
            .padding(.horizontal, 6)
            if let report = board.report {
                HStack(alignment: .bottom, spacing: 10) {
                    Text(report.tier.rawValue).publicText(ShareStyle.tier, color: AgentsStyle.tierInk(report.tier))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(BuildFormat.rolls(report.effectiveRolls)) / \(GradingFormat.oneDecimal(report.calibratedCeiling))")
                            .publicText(ShareStyle.rolls)
                        Text("eff. rolls · \(report.roleClass.displayName)")
                            .publicText(ShareStyle.precision, color: PublicColor.muted)
                    }
                    .padding(.bottom, 3)
                }
                .padding(.horizontal, 6)
                if let dock = board.dock {
                    Text(BuildOverviewWords.dockShort(dock)).publicText(ShareStyle.precision, color: PublicColor.amber)
                        .padding(.horizontal, 6)
                }
                if slots {
                    HStack(spacing: 0) {
                        ForEach(report.slots, id: \.slot) { slot in
                            let weakest = slot.slot == report.weakestSlot.slot
                            VStack(spacing: 2) {
                                Text("\(slot.slot.rawValue)")
                                    .publicText(ShareStyle.slot.colored(weakest ? PublicColor.amber : PublicColor.muted))
                                AgentSheetLCDFigure(text: BuildFormat.rolls(slot.effectiveRolls), amber: weakest, size: 13)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(EdgeInsets(top: 8, leading: 12, bottom: 9, trailing: 12))
                    .publicSurface(AgentSheetStyle.lcd(14))
                }
            } else {
                Text(ShareWords.ungraded(board.state)).publicText(ShareStyle.precision).padding(.horizontal, 6)
            }
            StationHairline()
            HStack {
                Text(footer.left)
                Spacer(minLength: 8)
                if let right = footer.right { Text(right) }
            }
            .publicText(ShareStyle.footer)
            .padding(.horizontal, 6)
        }
        .padding(EdgeInsets(top: 6, leading: 6, bottom: 12, trailing: 6))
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
    static let switchThumb = PublicSurface(shape: .capsule, paints: [.solid(PublicColor.white)], shadows: [])
    static let key = PublicSurface(
        shape: .rounded(18), paints: [.vertical([(0xD2D6DEFF, 0), (0xD2D6DEFF, 0.7), (0xC2C6D4FF, 1)])],
        shadows: [.inset(0, -1, 0, 0, 0xECEEF2FF), .outer(0, 2, 0, 0, 0x4B5364FF),
                  .outer(0, 8, 14, -8, 0x000000B3)]
    )
    static let switchOn = Color(rgba: 0xD2D6DEFF)
    static let card = AgentSheetStyle.card(26)
    static let tier = PublicTextStyle(44, .heavy, expanded: true, tracking: -0.02, maxScale: 1)
    static let rolls = PublicTextStyle(17, .semibold, tabular: true, maxScale: 1)
    static let identity = PublicTextStyle(12, color: PublicColor.figureDim, maxScale: 1)
    static let precision = PublicTextStyle(12, color: PublicColor.detail, maxScale: 1)
    static let slot = PublicTextStyle(11, color: PublicColor.muted, maxScale: 1)
    static let footer = PublicTextStyle(12, color: PublicColor.muted, maxScale: 1)
    static let toggle = PublicTextStyle(16)
}


private struct ShareImageLabel: View {
    var body: some View {
        Label("Share image", systemImage: "square.and.arrow.up")
            .publicText(PublicTextStyle(17, .semibold, color: PublicColor.chromePolishedInk))
            .frame(maxWidth: .infinity, minHeight: 54)
            .publicSurface(ShareStyle.key)
            .contentShape(.rect)
            .publicChromeSink()
    }
}
