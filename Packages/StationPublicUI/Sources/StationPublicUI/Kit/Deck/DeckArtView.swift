import StationCore
import StationDesignKit
import SwiftUI

enum DeckStyle {
    static let tileName = PublicTextStyle(15, .semibold, maxScale: 1.2)
    static let codexName = PublicTextStyle(13, .semibold, maxScale: 1.2)
    static let meta = PublicTextStyle(12, tabular: true, color: PublicColor.figureDim, maxScale: 1.2)
    static let selectedMeta = PublicTextStyle(13, tabular: true, color: PublicColor.inactiveMetal, maxScale: 1.2)
    /// A codex plate's wearer line may run into the plate's 10 pt trailing padding (05.3: "On Miyabi · R1" ends 7 pt
    /// from the edge), so a short name and refinement read whole. Longer lines still end in an ellipsis.
    static let metaOverhang: CGFloat = 6
    static let grade = PublicTextStyle(13, .heavy, expanded: true, maxScale: 1.2)
    static let rowName = PublicTextStyle(16, .semibold, maxScale: 1.2)
    static let bossRowName = PublicTextStyle(15, .semibold, maxScale: 1.2)
    static let sub = PublicTextStyle(13, tabular: true, color: PublicColor.detail, maxScale: 1.2)
    static let laneFigure = PublicTextStyle(15, .semibold, tabular: true, maxScale: 1.2)
    static let laneUnit = PublicTextStyle(13, .medium, tabular: true, color: PublicColor.muted, maxScale: 1.2)
    static let laneGrade = PublicTextStyle(17, .heavy, expanded: true, tracking: -0.01, maxScale: 1.2)
    static let laneDash = PublicTextStyle(13, .medium, color: PublicColor.faint, maxScale: 1.2)
    static let statName = PublicTextStyle(11, color: PublicColor.muted, maxScale: 1.2)
    static let yours = PublicTextStyle(13, tabular: true, maxScale: 1.2)
    static let res = PublicTextStyle(13, .semibold, tabular: true, maxScale: 1.2)
    static let headerTitle = PublicTextStyle(13, .semibold, maxScale: 1.2)
    /// The board sets 650, which SwiftUI's `Font.Weight` has no case or initializer for.
    static let monoHeaderTitle = PublicTextStyle(13, .bold, maxScale: 1.2)
    static let headerCount = PublicTextStyle(11, .medium, tabular: true, color: PublicColor.muted, maxScale: 1.2)
    static let laneLabel = PublicTextStyle(9, .medium, tracking: 0.12, color: PublicColor.faint, maxScale: 1.1)
    static let headerStar = PublicTextStyle(10, .semibold, maxScale: 1.1)
    static let galleryTitle = PublicTextStyle(20, .bold, maxScale: 1.2)
    static let galleryCount = PublicTextStyle(15, tabular: true, color: PublicColor.muted, maxScale: 1.2)
    /// 05.x sets the count after a Codex title in proportional figures: a lone "1" sits close.
    static let codexCount = PublicTextStyle(15, color: PublicColor.muted, maxScale: 1.2)
    static let noteTitle = PublicTextStyle(17, .bold, maxScale: 1.2)
    static let detail = PublicTextStyle(12, color: PublicColor.uidInk, maxScale: 1.2)
    static let stageBuffs = PublicTextStyle(15, .semibold, maxScale: 1.2)
    static let stageBuffsSmall = PublicTextStyle(13, .semibold, maxScale: 1.2)
    static let note = PublicTextStyle(13, color: PublicColor.muted, maxScale: 1.3)
    static let monogram = PublicTextStyle(34, .heavy, expanded: true, tracking: -0.02, color: PublicColor.inactiveMetal,
                                          maxScale: 1)
    static let noArt = PublicTextStyle(9, .medium, tracking: 0.12, color: PublicColor.faint, maxScale: 1)

    static let lamp: CGFloat = 6
    static let codexLine: CGFloat = 16
    static let buffRing: CGFloat = 2
    /// The glass capsule's own side padding, trimmed to Paper's: 05.1 holds the icons 7 from its left edge and the
    /// label 20 from its right, 05.2 holds them 4.5 and 15.5.
    static let stageBuffsInsets = EdgeInsets(top: 0, leading: -5, bottom: 0, trailing: 3)
    static let stageBuffsSmallInsets = EdgeInsets(top: 0, leading: -5.5, bottom: 0, trailing: 1)
    static let pip = CGSize(width: 5, height: 12)
    static let pipRadius: CGFloat = 1.5
    static let base: CGFloat = 2
    static let ledgerHeaderHeight: CGFloat = 44
    static let galleryHeaderHeight: CGFloat = 56
    static let stageBuffsHeight: CGFloat = 64
    static let monoCount: CGFloat = 11
    static let monoLane: CGFloat = 9
    static let headerInset: CGFloat = 4
    static let dim = 0.42
    nonisolated static let object: CGFloat = 88
    nonisolated static let objectTop: CGFloat = 16
    static let rowObject: CGFloat = 40
}

struct DeckArtView: View {
    let card: DeckCard
    var base: Color?
    @Environment(\.deckCell) private var cell

    var body: some View {
        GeometryReader { box in
            let p = DeckMorph.progress(box.size, cellHeight: cell.height)
            let late = isDisc ? 0 : DeckMorph.late(p)
            let shape = ChamferedRect(radius: DeckMorph.radius(p), cut: DeckMorph.cut * late)
            art(p, size: box.size)
                .frame(width: box.size.width, height: box.size.height)
                .overlay(alignment: .bottom) {
                    if let base { Rectangle().fill(base).frame(height: DeckStyle.base).opacity(late) }
                }
                .background(PublicColor.recess)
                .overlay {
                    CRTGlass(radius: DeckMorph.radius(p), depth: p < 0.5 ? .tile : .strip,
                             cached: p == 0 || p == 1, knownSize: box.size)
                        .equatable()
                }
                // The ledger cuts through the art, base and glass together. Keep its edge stroke outside the clip.
                .compositingGroup()
                .clipShape(shape)
                .overlay(alignment: .topTrailing) {
                    let cut = DeckMorph.cut * late
                    Path { path in
                        path.move(to: .zero)
                        path.addLine(to: CGPoint(x: cut, y: cut))
                    }
                    .stroke(card.edge, lineWidth: DeckMorph.cutEdge * late)
                    .frame(width: cut, height: cut)
                }
        }
        .accessibilityHidden(true)
    }

    private var isDisc: Bool {
        if case .discFace = card.art { true } else { false }
    }

    @ViewBuilder private func art(_ p: Double, size: CGSize) -> some View {
        let id = card.artID ?? card.id
        switch card.art {
        case .portrait(let url, let face):
            let framing = AgentArtFraming(face, role: .morph(p))
            FramedArtwork(url: url, slot: ArtworkSlot(.agent, .gallery, id),
                          framing: framing?.cacheName ?? "agent.top", progress: p, knownSize: size,
                          place: { image, frame in
                framing?.place(image: image, frame: frame) ?? Self.topAligned(image, in: frame)
            }) { initials(p, size: size) }
        case .bangboo(let url):
            FramedArtwork(url: url, slot: ArtworkSlot(.bangboo, .gallery, id),
                          framing: p == 0 ? "bangboo.tile" : "bangboo.avatar", progress: p, knownSize: size,
                          place: {
                BangbooCardFraming.place(image: $0, frame: $1, progress: p)
            }) { initials(p, size: size) }
        case .cutout(let url):
            FramedArtwork(url: url, slot: ArtworkSlot(.boss, .gallery, id),
                          framing: p == 0 ? "boss.tile" : "boss.avatar", progress: p, knownSize: size,
                          place: {
                Self.topAligned($0, in: $1, zoom: 1 + 0.4 * p)
            }) { initials(p, size: size) }
        case .object(let url):
            object(p) { side in
                PublicRemoteImage(url, fit: true, knownSize: CGSize(width: side, height: side)) {
                    initials(p, size: CGSize(width: side, height: side))
                }
            }
        case .discFace(let url):
            object(p) { side in
                PublicRemoteImage(url, fit: true, knownSize: CGSize(width: side, height: side)) {
                    Circle().fill(PublicColor.bezel)
                }.clipShape(.circle)
            }
        case .monogram(let initials, let label):
            monogram(initials, label: label, p: p, size: size)
        }
    }

    nonisolated private static func topAligned(_ image: CGSize, in frame: CGSize, zoom: CGFloat = 1) -> CGRect? {
        guard image.width > 0, image.height > 0 else { return nil }
        let scale = max(frame.width / image.width, frame.height / image.height) * zoom
        return CGRect(x: (frame.width - image.width * scale) / 2, y: frame.height * 0.22 * (1 - zoom),
                      width: image.width * scale, height: image.height * scale)
    }

    private func initials(_ p: Double, size: CGSize) -> some View {
        monogram(AgentsPortrait.monogram(card.name), label: nil, p: p, size: size)
    }

    private func object(_ p: Double, @ViewBuilder _ image: (CGFloat) -> some View) -> some View {
        let side = cell.object + (DeckStyle.rowObject - cell.object) * p
        let top = cell.objectTop + ((DeckMorph.avatar - DeckStyle.rowObject) / 2 - cell.objectTop) * p
        return image(side)
            .frame(width: side, height: side)
            .padding(.top, top)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func monogram(_ initials: String, label: String?, p: Double, size: CGSize) -> some View {
        VStack(spacing: 6) {
            Text(initials).publicText(DeckStyle.monogram).lineLimit(1).fixedSize()
                .scaleEffect(1 - 0.5 * p)
            if let label {
                Text(label).publicText(DeckStyle.noArt).lineLimit(1).fixedSize()
                    .opacity(1 - DeckMorph.early(p))
                    .frame(height: 12 * (1 - p))
            }
        }
        .offset(y: -(1 - p) * lift(size, labelled: label != nil))
        .frame(width: size.width, height: size.height)
    }

    private func lift(_ size: CGSize, labelled: Bool) -> CGFloat {
        guard let top = cell.monogramTop else { return max(0, size.height / 2 - (labelled ? 55 : 46)) }
        let stack: CGFloat = labelled ? 58 : 40
        return max(0, size.height / 2 - stack / 2 - top)
    }
}

extension EnvironmentValues {
    @Entry var deckCell = DeckCell.grid
}

nonisolated enum BangbooCardFraming {
    static func place(image: CGSize, frame: CGSize, progress: Double) -> CGRect? {
        guard image.width > 0, image.height > 0, frame.width > 0, frame.height > 0 else { return nil }
        // The portraits face left. In the gallery, the eyes sit near (0.40, 0.41) of the
        // square art canvas. Double the art and center that point above the nameplate.
        let side = min(frame.width, frame.height)
        let canvas = DeckMorph.lerp(
            CGRect(x: -0.30, y: -0.32, width: 2, height: 2),
            CGRect(x: -0.25, y: -0.09, width: 1.5, height: 1.5),
            progress
        )
        let scale = side * canvas.width / max(image.width, image.height)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(x: (frame.width - side) / 2 + side * canvas.midX - size.width / 2,
                      y: side * canvas.midY - size.height / 2,
                      width: size.width, height: size.height)
    }
}
