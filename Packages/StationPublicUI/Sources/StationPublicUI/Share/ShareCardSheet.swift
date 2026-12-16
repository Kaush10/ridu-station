import CoreGraphics
import StationDesignKit
import SwiftUI

/// One finished card: what it says, the skin it is cast in, and what the player lets it show. The views and the
/// exporter both draw from this, so a preview is the same drawing as the file.
nonisolated struct ShareCardSheet: Sendable {
    enum Subject: Hashable, Sendable {
        case agent(AgentShareCard, ShareCardOrientation)
        case endgame(EndgameShareCardModel)
    }

    let subject: Subject
    let skin: ShareCardSkin
    let privacy: ShareCardPrivacy

    static func agent(_ card: AgentShareCard, skin: ShareCardSkin = .hardware, orientation: ShareCardOrientation = .portrait,
                      privacy: ShareCardPrivacy = .init()) -> ShareCardSheet {
        ShareCardSheet(subject: .agent(card, orientation), skin: skin, privacy: privacy)
    }

    static func endgame(_ card: EndgameShareCardModel, skin: ShareCardSkin = .hardware,
                        privacy: ShareCardPrivacy = .init()) -> ShareCardSheet {
        ShareCardSheet(subject: .endgame(card), skin: skin, privacy: privacy)
    }

    /// The card's size in its own points. Exports are three times this.
    var size: CGSize { format.size }

    private var format: ShareCardFormat {
        switch subject {
        case .agent(_, let orientation): .agent(orientation)
        case .endgame: .endgame
        }
    }

    private enum Drawing {
        case agent(AgentShareCardDrawing)
        case endgame(EndgameShareCardDrawing)
    }

    private var drawing: Drawing {
        let theme = ShareCardTheme.of(skin)
        switch subject {
        case .agent(let card, let orientation):
            return .agent(AgentShareCardDrawing(card: card, theme: theme, orientation: orientation, privacy: privacy))
        case .endgame(let card):
            return .endgame(EndgameShareCardDrawing(card: card, theme: theme))
        }
    }

    /// The pictures this card needs, at the size an export prints them.
    var artworkRequests: [ShareCardArtwork.Request] {
        switch drawing {
        case .agent(let drawing): drawing.requests
        case .endgame(let drawing): drawing.requests
        }
    }

    var headings: [ShareCardHeading] {
        switch drawing {
        case .agent(let drawing): [drawing.heading]
        case .endgame(let drawing): drawing.headings
        }
    }

    func draw(_ pen: ShareCardPen, wordmark: CGImage?) {
        let owner: ShareCardOwner, footer: String?
        let drawing = drawing
        switch drawing {
        case .agent(let drawing): (owner, footer) = (drawing.card.owner, drawing.footer)
        case .endgame(let drawing): (owner, footer) = (drawing.card.owner, drawing.card.footer)
        }
        ShareCardChrome(theme: .of(skin), format: format, owner: owner, privacy: privacy, footer: footer, wordmark: wordmark).draw(pen)
        switch drawing {
        case .agent(let drawing): drawing.draw(pen)
        case .endgame(let drawing): drawing.draw(pen)
        }
    }

    /// What VoiceOver reads for the whole card.
    var accessibilityLabel: String {
        let owner: ShareCardOwner, words: [String?]
        switch subject {
        case .agent(let card, _):
            owner = card.owner
            words = ["\(card.name) share card", "level \(card.level)", "Mindscape \(card.mindscape)",
                     card.grade.map { "build grade \($0.tier.rawValue)" } ?? "not graded", card.engine?.name]
        case .endgame(let card):
            owner = card.owner
            words = ["\(card.title) share card", card.summary]
        }
        return (words.compactMap(\.self) + [owner.nickname] + owner.standing(privacy)
            + (privacy.showsUID ? ["UID \(owner.uid)"] : [])).joined(separator: ", ")
    }
}

/// A card's drawing at its own size, or the part of it inside `band`.
struct ShareCardCanvas: View {
    let sheet: ShareCardSheet
    let artwork: ShareCardArtwork
    /// The strip to draw, in card points; nil draws the whole card, scaled to fit.
    var band: CGRect?

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: band == nil,
               renderer: Self.painter(sheet, artwork, band: band, wordmark: BrushWordmark.images[.riduStation])) {
            ForEach(sheet.headings, id: \.self) { ShareCardHeadingSymbol(heading: $0).tag($0) }
        }
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.large)
    }

    /// Off the main actor: an asynchronous canvas calls its renderer from the render thread.
    private nonisolated static func painter(_ sheet: ShareCardSheet, _ artwork: ShareCardArtwork, band: CGRect?,
                                            wordmark: CGImage?) -> @Sendable (inout GraphicsContext, CGSize) -> Void {
        { context, size in
            if let band {
                context.translateBy(x: -band.minX, y: -band.minY)
            } else {
                context.scaleBy(x: size.width / sheet.size.width, y: size.height / sheet.size.height)
            }
            sheet.draw(ShareCardPen(context: context, visible: band ?? CGRect(origin: .zero, size: sheet.size), artwork: artwork),
                       wordmark: wordmark)
        }
    }
}

/// A card on screen at whatever width it is given. It loads its own pictures and fills them in as they arrive.
private struct ShareCardPreview: View {
    let sheet: ShareCardSheet
    @State private var artwork = ShareCardArtwork.loading

    var body: some View {
        ShareCardCanvas(sheet: sheet, artwork: artwork)
            .aspectRatio(sheet.size, contentMode: .fit)
            .task(id: sheet.artworkRequests) {
                let loaded = await ShareCardArtwork.load(sheet.artworkRequests)
                if !Task.isCancelled { artwork = loaded }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(sheet.accessibilityLabel)
            .accessibilityAddTraits(.isImage)
    }
}

/// An agent's build as a share card: portrait or landscape, with or without a grade.
struct AgentShareCardView: View {
    let card: AgentShareCard
    var skin = ShareCardSkin.hardware
    var orientation = ShareCardOrientation.portrait
    var privacy = ShareCardPrivacy()

    var body: some View {
        ShareCardPreview(sheet: .agent(card, skin: skin, orientation: orientation, privacy: privacy))
    }
}

/// A Deadly Assault or Shiyu Defense cycle as a share card.
struct EndgameShareCardView: View {
    let card: EndgameShareCardModel
    var skin = ShareCardSkin.hardware
    var privacy = ShareCardPrivacy()

    var body: some View {
        ShareCardPreview(sheet: .endgame(card, skin: skin, privacy: privacy))
    }
}
