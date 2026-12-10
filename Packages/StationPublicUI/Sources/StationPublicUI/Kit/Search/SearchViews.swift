import StationCore
import StationDesignKit
import SwiftUI

enum SearchStyle {
    static let header = PublicTextStyle(13, .semibold, color: PublicColor.muted)
    static let headerCount = PublicTextStyle(13, tabular: true, color: PublicColor.faint)
    static let chip = PublicTextStyle(15, .semibold)
    static let facet = PublicTextStyle(15, color: PublicColor.detail)
    static let count = PublicTextStyle(15, tabular: true, color: PublicColor.muted)
    static let name = PublicTextStyle(16, .semibold)
    static let detail = PublicTextStyle(13, color: PublicColor.detail)
    static let wellDetail = PublicTextStyle(13, color: PublicColor.muted)
    static let fix = PublicTextStyle(14, .semibold)
    static let figure = PublicTextStyle(14, .semibold, tabular: true, color: PublicColor.up)
    static let monogram = PublicTextStyle(12, .bold, tracking: 0.06, color: PublicColor.faint)
    static let kicker = PublicTextStyle(11, .semibold, tracking: 0.1, color: PublicColor.muted)
    static let title = PublicTextStyle(24, .bold, tracking: -0.01)
    static let body = PublicTextStyle(15, color: PublicColor.detail)
    static let bare = PublicTextStyle(15, .semibold)

    static let cardRadius: CGFloat = 28
    static let tileRadius = PublicRadius.lcd
    static let avatar: CGFloat = 36
    static let tile: CGFloat = 40
    static let chipIcon: CGFloat = 18
    static let detailIcon: CGFloat = 14
    static let fixIcon: CGFloat = 16
    static let lamp: CGFloat = 7
    static let dividerInset: CGFloat = 58
}

/// A token in the field: official art or the rank stamp, then its title. Search tokens are UIKit-backed, so the art
/// must already sit in the image cache.
struct SearchTokenLabel: View {
    let title: String
    let icon: SearchTokenIcon

    var body: some View {
        switch icon {
        case let .art(url):
            if let image = OfficialIcon.cachedImage(url) {
                Label { Text(title) } icon: { image }
            } else {
                Text(title)
            }
        case let .rank(rank):
            Label { Text(title) } icon: { SearchRankStamp.image(rank) }
        case .none:
            Text(title)
        }
    }
}

struct SearchRankStamp: View {
    let rank: Rarity

    var body: some View {
        PublicRankChip(rank.rawValue, color: Self.ink(rank)).accessibilityLabel(SearchRowFacts.rankTitle(rank))
    }

    static func ink(_ rank: Rarity) -> Color {
        switch rank {
        case .s: PublicColor.rankS
        case .a: PublicColor.rankA
        default: PublicColor.detail
        }
    }

    private static var rendered: [Rarity: Image] = [:]

    /// The stamp as an image, for the field's UIKit-backed tokens.
    static func image(_ rank: Rarity) -> Image? {
        if let image = rendered[rank] { return image }
        let renderer = ImageRenderer(content: SearchRankStamp(rank: rank).environment(\.colorScheme, .dark))
        renderer.scale = 3
        guard let cgImage = renderer.cgImage else { return nil }
        let image = Image(decorative: cgImage, scale: 3).renderingMode(.original)
        rendered[rank] = image
        return image
    }
}

private struct SearchTokenIconView: View {
    let icon: SearchTokenIcon
    let size: CGFloat

    var body: some View {
        switch icon {
        case let .art(url): OfficialIcon(url: url, size: size)
        case let .rank(rank): SearchRankStamp(rank: rank)
        case .none: EmptyView()
        }
    }
}

private struct SearchTokenChip: View {
    let title: String
    let icon: SearchTokenIcon

    var body: some View {
        HStack(spacing: 6) {
            SearchTokenIconView(icon: icon, size: SearchStyle.chipIcon)
            Text(title).publicText(SearchStyle.chip).lineLimit(1)
        }
        .padding(.leading, 7)
        .padding(.trailing, 11)
        .frame(height: 30)
        .background(PublicColor.bezel, in: .capsule)
    }
}

private struct SearchAvatarView: View {
    let avatar: SearchAvatar

    var body: some View {
        switch avatar {
        case let .portrait(url, tint):
            PublicRemoteImage(url, focus: .top) { Color.clear }
                .frame(width: SearchStyle.avatar, height: SearchStyle.avatar)
                .background(url == nil ? Attribute.tint(tint).opacity(0.34) : PublicColor.bezel)
                .clipShape(.circle)
        case let .tile(url, fit, monogram):
            ZStack {
                PublicColor.sidebarChamber
                if url == nil {
                    Text(monogram).publicText(SearchStyle.monogram).lineLimit(1).minimumScaleFactor(0.6)
                } else {
                    PublicRemoteImage(url, focus: UnitPoint(x: 0.3, y: 0.3), fit: fit) {
                        Text(monogram).publicText(SearchStyle.monogram)
                    }
                    .padding(fit ? 4 : 0)
                }
            }
            .frame(width: SearchStyle.tile, height: SearchStyle.tile)
            .clipShape(.rect(cornerRadius: SearchStyle.tileRadius))
            .overlay { RoundedRectangle(cornerRadius: SearchStyle.tileRadius).strokeBorder(PublicColor.hairline) }
        }
    }
}

private struct SearchRowLabel: View {
    let row: SearchRowFacts
    var matched: Range<String.Index>?
    var detail: String?
    var detailStyle = SearchStyle.detail
    var showsIcons = true

    var body: some View {
        HStack(spacing: 12) {
            SearchAvatarView(avatar: row.avatar)
            VStack(alignment: .leading, spacing: 1) {
                Self.name(row.name, matched: matched).publicText(SearchStyle.name).lineLimit(1)
                HStack(spacing: 4) {
                    if showsIcons {
                        ForEach(row.icons, id: \.self) { OfficialIcon(url: $0, size: SearchStyle.detailIcon) }
                    }
                    Text(detail ?? row.detail).publicText(detailStyle).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let figure = row.figure {
                HStack(spacing: 6) {
                    OfficialIcon(url: figure.icon, size: SearchStyle.fixIcon)
                    Text(figure.value).publicText(SearchStyle.figure, color: figure.isGood ? PublicColor.up : PublicColor.detail)
                }
            }
        }
    }

    static func name(_ name: String, matched: Range<String.Index>?) -> Text {
        guard let matched else { return Text(name) }
        let head = Text(name[name.startIndex..<matched.lowerBound])
        let typed = Text(name[matched]).fontWeight(.heavy)
        let tail = Text(name[matched.upperBound...])
        return Text("\(head)\(typed)\(tail)")
    }
}

private struct SearchFixButton<Token: SearchToken>: View {
    let fix: SearchSuggestions<Token>.Fix
    var height: CGFloat = 30
    let apply: (SearchRecoveryAction<Token>) -> Void

    var body: some View {
        Button { apply(fix.action) } label: {
            HStack(spacing: 5) {
                SearchTokenIconView(icon: fix.icon, size: SearchStyle.fixIcon)
                Text(fix.label).publicText(SearchStyle.fix).lineLimit(1)
            }
            .padding(.leading, fix.icon == .none ? 12 : 8)
            .padding(.trailing, fix.icon == .none ? 12 : 11)
            .frame(height: height)
            .background(PublicColor.bezel, in: .capsule)
        }
        .buttonStyle(.plain)
    }
}

struct SearchSuggestionsList<Token: SearchToken>: View {
    let suggestions: SearchSuggestions<Token>
    let apply: (SearchRecoveryAction<Token>) -> Void
    let open: (String) -> Void

    var body: some View {
        if !suggestions.isEmpty {
            if !suggestions.filters.isEmpty {
                Section {
                    ForEach(suggestions.filters) { filter in
                        let place = SearchRowPlace(filter.id, in: suggestions.filters.map(\.id))
                        HStack(spacing: 12) {
                            SearchTokenChip(title: filter.title, icon: filter.icon)
                            Text(filter.facet).publicText(SearchStyle.facet).frame(maxWidth: .infinity, alignment: .leading)
                            Text(filter.count).publicText(SearchStyle.count)
                        }
                        .frame(minHeight: 52)
                        .searchCompletion(filter.token)
                        .searchRow(place)
                    }
                } header: {
                    Text("Filters").publicText(SearchStyle.header)
                }
            }
            Section {
                ForEach(suggestions.matches.rows) { match in
                    let place = SearchRowPlace(match.id, in: suggestions.matches.rows.map(\.id))
                    Button { open(match.id) } label: {
                        SearchRowLabel(row: match.row, matched: match.matched).frame(minHeight: 56).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .searchRow(place)
                }
            } header: {
                HStack {
                    Text(suggestions.matches.title).publicText(SearchStyle.header)
                    Spacer()
                    Text(suggestions.matches.count).publicText(SearchStyle.headerCount)
                }
            }
            if let miss = suggestions.outside {
                Section {
                    HStack(spacing: 12) {
                        Button { open(miss.match.id) } label: {
                            SearchRowLabel(row: miss.match.row, matched: miss.match.matched, detail: miss.reason)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        SearchFixButton(fix: miss.fix, apply: apply)
                    }
                    .frame(minHeight: 60)
                    .searchRow(SearchRowPlace(first: true, last: true))
                } header: {
                    Text("Outside these filters").publicText(SearchStyle.header)
                }
            }
        }
    }
}

private struct SearchRowPlace {
    let first: Bool
    let last: Bool

    init(first: Bool, last: Bool) {
        self.first = first
        self.last = last
    }

    init<ID: Equatable>(_ id: ID, in ids: [ID]) {
        self.init(first: ids.first == id, last: ids.last == id)
    }
}

private extension View {
    func searchRow(_ place: SearchRowPlace) -> some View {
        let radius = PublicRadius.drawerTile
        return padding(.leading, 10)
            .padding(.trailing, 14)
            .overlay(alignment: .top) {
                if !place.first { PublicColor.hairline.frame(height: 1).padding(.leading, SearchStyle.dividerInset) }
            }
            .listRowInsets(EdgeInsets(top: 0, leading: PublicMetric.gutter, bottom: 0, trailing: PublicMetric.gutter))
            .listRowSeparator(.hidden)
            .listRowBackground(
                UnevenRoundedRectangle(topLeadingRadius: place.first ? radius : 0,
                                       bottomLeadingRadius: place.last ? radius : 0,
                                       bottomTrailingRadius: place.last ? radius : 0,
                                       topTrailingRadius: place.first ? radius : 0)
                    .fill(PublicColor.recess)
                    .padding(.horizontal, PublicMetric.gutter)
            )
    }
}

struct SearchRecoveryCard<Token: SearchToken>: View {
    let card: SearchRecoveryCardModel<Token>
    let apply: (SearchRecoveryAction<Token>) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var taps = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Circle().fill(PublicColor.lampOff).frame(width: SearchStyle.lamp, height: SearchStyle.lamp)
                    Text(card.kicker).publicText(SearchStyle.kicker)
                }
                Text(card.title).publicText(SearchStyle.title).fixedSize(horizontal: false, vertical: true)
                if !card.body.isEmpty {
                    Text(card.body).publicText(SearchStyle.body).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !card.fixes.isEmpty {
                VStack(spacing: 0) {
                    ForEach(card.fixes) { row in
                        HStack(spacing: 12) {
                            SearchRowLabel(row: row.row, detailStyle: SearchStyle.wellDetail, showsIcons: false)
                            SearchFixButton(fix: row.fix, height: 32, apply: tap)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 60)
                        .overlay(alignment: .top) {
                            if row.id != card.fixes.first?.id { PublicColor.hairline.frame(height: 1) }
                        }
                    }
                }
                .background(PublicColor.sidebarChamber, in: .rect(cornerRadius: PublicRadius.drawerGroup))
            }
            HStack {
                ForEach(card.actions) { fix in
                    if fix.id != card.actions.first?.id { Spacer(minLength: 12) }
                    Button { tap(fix.action) } label: { Text(fix.label).publicText(SearchStyle.bare) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
        }
        .padding(.top, 22)
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .background(PublicColor.recess, in: .rect(cornerRadius: SearchStyle.cardRadius))
        .overlay { RoundedRectangle(cornerRadius: SearchStyle.cardRadius).strokeBorder(PublicColor.hairline) }
        .sensoryFeedback(PublicHaptics.selection, trigger: taps)
    }

    private func tap(_ action: SearchRecoveryAction<Token>) {
        taps += 1
        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) { apply(action) }
    }
}

extension SearchRecoveryCard {
    init<Query: StationSearchQuery>(_ card: SearchRecoveryCardModel<Token>, query: Binding<Query>) where Query.Token == Token {
        self.init(card: card) { query.wrappedValue.apply($0) }
    }
}

/// What the field needs from a surface. Several surfaces can share one field, so a page that swaps lists keeps one
/// `.searchable` and its own identity.
struct StationSearchFace<Query: StationSearchQuery> {
    let prompt: String
    let suggestions: (Query) -> SearchSuggestions<Query.Token>
    let title: (Query.Token) -> String
    let icon: (Query.Token) -> SearchTokenIcon
    let tokenIcons: [URL?]

    init<Surface: StationSearchSurface>(_ surface: Surface) where Surface.Query == Query {
        prompt = surface.prompt
        suggestions = surface.suggestions(for:)
        title = surface.title(of:)
        icon = surface.icon(of:)
        tokenIcons = surface.tokenIcons
    }
}

struct StationSearch<Query: StationSearchQuery>: ViewModifier {
    @Binding var query: Query
    let surface: StationSearchFace<Query>
    @Binding var isPresented: Bool
    var placesField = true
    var open: (String) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fixes = 0
    @State private var warmed = false

    private struct Feedback: Equatable {
        let tokens: Int
        let fixes: Int
    }

    func body(content: Content) -> some View {
        let suggestions = surface.suggestions(query)
        content
            .searchable(text: $query.text, tokens: tokens, isPresented: $isPresented, placement: .toolbar,
                        prompt: Text(surface.prompt)) { token in
                SearchTokenLabel(title: surface.title(token), icon: surface.icon(token)).id(warmed)
            }
            .searchSuggestions {
                SearchSuggestionsList(suggestions: suggestions, apply: fix, open: open)
            }
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .onAppear(perform: Self.fillTokens)
            .task {
                await OfficialIcon.warm(surface.tokenIcons)
                warmed = true
            }
            .toolbar {
                #if os(iOS)
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
                #endif
            }
            #if os(iOS)
            // Left out, the field item comes back on its own; the field leaves with its bar instead.
            .toolbarVisibility(placesField ? .automatic : .hidden, for: .bottomBar)
            #endif
            .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: query.tokens)
            .sensoryFeedback(PublicHaptics.selection, trigger: Feedback(tokens: query.tokens.count, fixes: fixes)) { old, new in
                new.tokens > old.tokens || new.fixes != old.fixes
            }
    }

    /// The token's one public knob is its fill. UIKit keeps its height and corners.
    private static func fillTokens() {
        #if os(iOS)
        UISearchTextField.appearance().tokenBackgroundColor = UIColor(PublicColor.bezel)
        #endif
    }

    private var tokens: Binding<[Query.Token]> {
        Binding(get: { query.tokens }, set: { query.setTokens($0) })
    }

    private func fix(_ action: SearchRecoveryAction<Query.Token>) {
        fixes += 1
        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) { query.apply(action) }
    }
}

extension View {
    func stationSearch<Surface: StationSearchSurface>(_ query: Binding<Surface.Query>, in surface: Surface,
                                                      isPresented: Binding<Bool>, placesField: Bool = true,
                                                      open: @escaping (String) -> Void = { _ in }) -> some View {
        stationSearch(query, in: StationSearchFace(surface), isPresented: isPresented, placesField: placesField,
                      open: open)
    }

    func stationSearch<Query: StationSearchQuery>(_ query: Binding<Query>, in face: StationSearchFace<Query>,
                                                  isPresented: Binding<Bool>, placesField: Bool = true,
                                                  open: @escaping (String) -> Void = { _ in }) -> some View {
        modifier(StationSearch(query: query, surface: face, isPresented: isPresented, placesField: placesField,
                               open: open))
    }
}
