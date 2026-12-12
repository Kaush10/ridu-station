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
    static let divider = PublicColor.white.opacity(PublicInkLevel.ghost)
    static let sectionGap: CGFloat = 22
    static let headerGap: CGFloat = 6
    static let headerInset: CGFloat = 4
    static let filterRow: CGFloat = 52
    static let portraitRow: CGFloat = 56
    static let tileRow: CGFloat = 60
    /// The first header sits 20 pt under the compact head, which ends where the page's content starts.
    static let suggestionsTop: CGFloat = 20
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
}

struct SearchTokenIconView: View {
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
    var nameLines = 1

    var body: some View {
        HStack(spacing: 12) {
            SearchAvatarView(avatar: row.avatar)
            VStack(alignment: .leading, spacing: 1) {
                Self.name(row.name, matched: matched).publicText(SearchStyle.name).lineLimit(nameLines)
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
    var leading: CGFloat = 7
    var trailing: CGFloat = 10
    let apply: (SearchRecoveryAction<Token>) -> Void

    var body: some View {
        Button { apply(fix.action) } label: {
            HStack(spacing: 5) {
                SearchTokenIconView(icon: fix.icon, size: SearchStyle.fixIcon)
                Text(fix.label).publicText(SearchStyle.fix).lineLimit(1)
            }
            .padding(.leading, fix.icon == .none ? 12 : leading)
            .padding(.trailing, fix.icon == .none ? 12 : trailing)
            .frame(height: height)
            .background(PublicColor.bezel, in: .capsule)
        }
        .buttonStyle(.plain)
    }
}

struct SearchSuggestionsList<Token: SearchToken>: View {
    let suggestions: SearchSuggestions<Token>
    let commit: (Token) -> Void
    let apply: (SearchRecoveryAction<Token>) -> Void
    let open: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SearchStyle.sectionGap) {
            if !suggestions.filters.isEmpty {
                SearchSuggestionSection(title: "Filters") {
                    ForEach(suggestions.filters) { filter in
                        Button { commit(filter.token) } label: {
                            HStack(spacing: 12) {
                                SearchTokenChip(title: filter.title, icon: filter.icon)
                                Text(filter.facet).publicText(SearchStyle.facet)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(filter.count).publicText(SearchStyle.count)
                            }
                            .searchRow(minHeight: SearchStyle.filterRow, divider: filter.id != suggestions.filters.first?.id,
                                       inset: 0)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            SearchSuggestionSection(title: suggestions.matches.title, count: suggestions.matches.count) {
                ForEach(suggestions.matches.rows) { match in
                    Button { open(match.id) } label: {
                        SearchRowLabel(row: match.row, matched: match.matched)
                            .searchRow(minHeight: match.row.avatar.rowHeight,
                                       divider: match.id != suggestions.matches.rows.first?.id,
                                       inset: match.row.avatar.dividerInset)
                    }
                    .buttonStyle(.plain)
                }
            }
            if let miss = suggestions.outside {
                SearchSuggestionSection(title: "Outside these filters") {
                    HStack(spacing: 12) {
                        Button { open(miss.match.id) } label: {
                            SearchRowLabel(row: miss.match.row, matched: miss.match.matched, detail: miss.reason)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        SearchFixButton(fix: miss.fix, apply: apply)
                    }
                    .searchRow(minHeight: SearchStyle.tileRow, divider: false)
                }
            }
        }
        .padding(.horizontal, PublicMetric.gutter)
        .padding(.top, SearchStyle.suggestionsTop)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A header over a recessed group. A section with no rows keeps its header, so its count still reads.
private struct SearchSuggestionSection<Rows: View>: View {
    let title: String
    var count: String?
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: SearchStyle.headerGap) {
            HStack {
                Text(title).publicText(SearchStyle.header)
                Spacer(minLength: 8)
                if let count { Text(count).publicText(SearchStyle.headerCount) }
            }
            .padding(.horizontal, SearchStyle.headerInset)
            Group(subviews: rows) { subviews in
                if !subviews.isEmpty {
                    VStack(spacing: 0) { subviews }
                        .background(PublicColor.recess, in: .rect(cornerRadius: PublicRadius.drawerTile))
                        .clipShape(.rect(cornerRadius: PublicRadius.drawerTile))
                }
            }
        }
    }
}

private extension SearchAvatar {
    var rowHeight: CGFloat {
        if case .portrait = self { SearchStyle.portraitRow } else { SearchStyle.tileRow }
    }

    /// Portrait rows rule from the name; tile rows rule edge to edge.
    var dividerInset: CGFloat {
        if case .portrait = self { SearchStyle.dividerInset } else { 0 }
    }
}

private extension View {
    func searchRow(minHeight: CGFloat, divider: Bool, inset: CGFloat = SearchStyle.dividerInset) -> some View {
        padding(.leading, 10)
            .padding(.trailing, 14)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .contentShape(.rect)
            .overlay(alignment: .top) {
                if divider { SearchStyle.divider.frame(height: 1).padding(.leading, inset) }
            }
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
                    Text(card.kicker).fixedPublicFont(.lcd(11, .semibold)).tracking(1.1).foregroundStyle(PublicColor.muted)
                }
                Text(card.title).publicText(SearchStyle.title).fixedSize(horizontal: false, vertical: true)
                if !card.body.isEmpty {
                    Text(card.body).publicText(SearchStyle.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !card.fixes.isEmpty {
                VStack(spacing: 0) {
                    ForEach(card.fixes) { row in
                        HStack(spacing: 12) {
                            SearchRowLabel(row: row.row, detailStyle: SearchStyle.wellDetail, showsIcons: false, nameLines: 2)
                            SearchFixButton(fix: row.fix, height: 32, leading: 8, trailing: 11, apply: tap)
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
/// field and its own identity.
struct StationSearchFace<Query: StationSearchQuery> {
    let prompt: String
    let suggestions: (Query) -> SearchSuggestions<Query.Token>
    let title: (Query.Token) -> String
    let icon: (Query.Token) -> SearchTokenIcon

    init<Surface: StationSearchSurface>(_ surface: Surface) where Surface.Query == Query {
        prompt = surface.prompt
        suggestions = surface.suggestions(for:)
        title = surface.title(of:)
        icon = surface.icon(of:)
    }
}

extension EnvironmentValues {
    /// The suggestions the page's results give way to while the field is editing and has something to offer.
    @Entry var stationSearchSuggestions: AnyView?
}

struct StationSearch<Query: StationSearchQuery>: ViewModifier {
    @Binding var query: Query
    let surface: StationSearchFace<Query>
    /// Whether the field is editing. A caller sets it to open the keyboard, as a search link does.
    @Binding var focused: Bool
    var placesField = true
    var underHead: PublicRoot?
    var open: (String) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var selected: Query.Token?
    @State private var dictation = StationDictation()
    @State private var dictationAlert: StationDictation.Phase?
    @State private var fixes = 0

    private struct Feedback: Equatable {
        let tokens: Int
        let fixes: Int
    }

    func body(content: Content) -> some View {
        let suggestions = focused ? surface.suggestions(query) : nil
        content
            .environment(\.stationSearchSuggestions, suggestions.flatMap { suggestions in
                suggestions.offers ? AnyView(SearchSuggestionsList(suggestions: suggestions, commit: commit, apply: fix,
                                                                   open: open)) : nil
            })
            .safeAreaBar(edge: .bottom) {
                if placesField {
                    StationSearchBar(prompt: surface.prompt, text: text, tokens: query.tokens, selected: selected,
                                     focused: $focused, dictation: dictation, title: surface.title, icon: surface.icon,
                                     edit: edit, backspace: backspace)
                        .modifier(SearchUnderHeadScrim(root: underHead))
                }
            }
            .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: query.tokens)
            .sensoryFeedback(PublicHaptics.selection, trigger: Feedback(tokens: query.tokens.count, fixes: fixes)) { old, new in
                new.tokens > old.tokens || new.fixes != old.fixes
            }
            .onChange(of: focused) { _, editing in
                if !editing { change { $0.end() } }
            }
            .onAppear(perform: dictation.refresh)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { dictation.refresh() }
            }
            .onDisappear(perform: dictation.stop)
            .onChange(of: dictation.phase) { was, phase in
                if was == .asking || was == .listening, phase == .denied || phase == .unavailable { dictationAlert = phase }
            }
            .alert(dictationAlert == .denied ? "Allow the microphone and speech recognition in Settings to dictate a search."
                                             : "On-device dictation isn\u{2019}t available right now.",
                   isPresented: Binding { dictationAlert != nil } set: {
                       if !$0 { dictationAlert = nil; dictation.refresh() }
                   }) {
                if dictationAlert == .denied {
                    #if os(iOS)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    #endif
                    Button("Cancel", role: .cancel) {}
                } else {
                    Button("OK", role: .cancel) {}
                }
            }
    }

    private var text: Binding<String> {
        Binding { query.text } set: { typed in change { $0.type(typed) } }
    }

    private func change(_ edit: (inout SearchEditing<Query.Token>) -> Void) {
        var editing = SearchEditing(text: query.text, tokens: query.tokens, selected: selected)
        edit(&editing)
        var next = query
        next.text = editing.text
        next.setTokens(editing.tokens)
        if next != query { query = next }
        if editing.selected != selected { selected = editing.selected }
    }

    private func backspace() -> Bool {
        var spent = false
        change { spent = $0.backspace() }
        return spent
    }

    private func edit(_ edit: StationSearchEdit<Query.Token>) {
        switch edit {
        case let .select(token): change { $0.select(token) }
        case let .remove(token): change { $0.remove(token) }
        case .clear:
            dictation.stop()
            change { $0.clear() }
        case .end:
            dictation.stop()
            change { $0.end() }
            focused = false
        case .cancel:
            dictation.stop()
            change { $0.clear() }
            focused = false
        case .dictate: dictate()
        }
    }

    private func dictate() {
        switch dictation.phase {
        case .listening, .asking:
            dictation.stop()
        case .denied, .unavailable:
            dictationAlert = dictation.phase
        case .idle:
            let base = query.text
            Task {
                await dictation.start { transcript in change { $0.type(SearchEditing<Query.Token>.merge(base, transcript)) } }
            }
        }
    }

    private func commit(_ token: Query.Token) {
        change { $0.commit(token) }
    }

    private func fix(_ action: SearchRecoveryAction<Query.Token>) {
        fixes += 1
        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) { query.apply(action) }
    }
}

private struct StationSearchResults: ViewModifier {
    @Environment(\.stationSearchSuggestions) private var suggestions

    func body(content: Content) -> some View {
        if let suggestions {
            suggestions
        } else {
            content
        }
    }
}

/// The open Top Drawer's scrim covers the search field too (03.9). The field's capsule dims with it, and a tap there
/// falls through to the scrim, which closes the drawer.
private struct SearchUnderHeadScrim: ViewModifier {
    let root: PublicRoot?
    @Environment(PublicNavigation.self) private var navigation: PublicNavigation?

    func body(content: Content) -> some View {
        let open = root.flatMap { navigation?.detent(of: $0) }.map { $0 != .compact } ?? false
        content
            .environment(\.searchFieldScrim, open ? PublicHeadBackdrop.scrimOpacity : 0)
            .allowsHitTesting(!open)
            .animation(PublicMotion.headFade, value: open)
    }
}

extension View {
    /// `underHead` names the root whose Top Drawer scrim also covers the field (Paper 03.9).
    func stationSearch<Surface: StationSearchSurface>(_ query: Binding<Surface.Query>, in surface: Surface,
                                                      isPresented: Binding<Bool>, placesField: Bool = true,
                                                      underHead: PublicRoot? = nil,
                                                      open: @escaping (String) -> Void = { _ in }) -> some View {
        stationSearch(query, in: StationSearchFace(surface), isPresented: isPresented, placesField: placesField,
                      underHead: underHead, open: open)
    }

    func stationSearch<Query: StationSearchQuery>(_ query: Binding<Query>, in face: StationSearchFace<Query>,
                                                  isPresented: Binding<Bool>, placesField: Bool = true,
                                                  underHead: PublicRoot? = nil,
                                                  open: @escaping (String) -> Void = { _ in }) -> some View {
        modifier(StationSearch(query: query, surface: face, focused: isPresented, placesField: placesField,
                               underHead: underHead, open: open))
    }

    /// The page's results, which give way to the field's suggestions while it edits.
    func stationSearchResults() -> some View {
        modifier(StationSearchResults())
    }
}
