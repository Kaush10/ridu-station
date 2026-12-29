import Foundation
import StationCore

/// The Codex deck as it stood when a kit or a Bangboo was opened from it. The detail pages through this order, so a
/// sync can't reshuffle it under the open sheet.
struct CodexBrowse: Hashable {
    let route: CodexSheetRoute
    let uid: GameUID?
    let pages: [CodexPage]

    /// Nil for a sheet that doesn't page. Owned agents open their build instead, so they aren't among a kit's pages.
    init?(opening route: CodexSheetRoute, from deck: CodexDeck, catalog: PublicCatalog, uid: GameUID?) {
        guard CodexPage(route, in: catalog) != nil else { return nil }
        self.route = route
        self.uid = uid
        pages = deck.order.compactMap { target in
            guard case .route(let route) = target else { return nil }
            return CodexPage(route, in: catalog)
        }
    }

    /// Empty once another profile is selected: what was its own and what was catalog no longer holds.
    func order(on uid: GameUID?) -> [CodexPage] { uid == self.uid ? pages : [] }
}

/// A kit or a Bangboo, by its catalog ID. One the catalog has no ID for, such as an agent only announced, goes by name.
struct CodexPage: Hashable {
    let id: Int?
    let name: String

    func matches(_ other: CodexPage) -> Bool {
        if let id, let otherID = other.id { return id == otherID }
        return CodexKey.normalize(name) == CodexKey.normalize(other.name)
    }
}

extension CodexPage {
    init(_ agent: CatalogAgent) { self.init(id: agent.id.rawValue, name: agent.name) }

    init(_ bangboo: CatalogBangboo) { self.init(id: bangboo.id, name: bangboo.name) }

    init?(_ route: CodexSheetRoute, in catalog: PublicCatalog) {
        switch route {
        case .agentKit(let name):
            self = catalog.agent(named: name).map { CodexPage($0) } ?? CodexPage(id: nil, name: name)
        case .bangboo(let name):
            let key = CodexKey.normalize(name)
            self = catalog.bangboos.first { CodexKey.normalize($0.name) == key }.map { CodexPage($0) }
                ?? CodexPage(id: nil, name: name)
        default:
            return nil
        }
    }
}

/// What a kit or Bangboo sheet pages through: the deck it was opened from, else the whole catalog.
struct CodexPager: Hashable {
    let pages: [CodexPage]
    let index: Int?

    init(_ route: CodexSheetRoute, browse: CodexBrowse?, catalog: PublicCatalog, uid: GameUID?) {
        let current = CodexPage(route, in: catalog)
        func place(in pages: [CodexPage]) -> Int? {
            current.flatMap { current in pages.firstIndex { $0.matches(current) } }
        }
        let browseOrder = browse?.order(on: uid) ?? []
        if !browseOrder.isEmpty {
            let byID: [Int: CodexPage]
            switch route {
            case .agentKit:
                byID = Dictionary(catalog.agents.map { ($0.id.rawValue, CodexPage($0)) }, uniquingKeysWith: { first, _ in first })
            case .bangboo:
                byID = Dictionary(
                    catalog.bangboos.compactMap { bangboo in bangboo.id.map { ($0, CodexPage(bangboo)) } },
                    uniquingKeysWith: { first, _ in first }
                )
            default:
                byID = [:]
            }
            // An ID the catalog has since dropped leaves the order.
            let listed = browseOrder.compactMap { page -> CodexPage? in
                guard let id = page.id else { return page }
                return byID[id]
            }
            if let index = place(in: listed) {
                pages = listed
                self.index = index
                return
            }
        }
        let everyone: [CodexPage]
        switch route {
        case .agentKit:
            everyone = catalog.agents.map { CodexPage($0) }
        case .bangboo:
            everyone = catalog.bangboos.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                .map { CodexPage($0) }
        default:
            everyone = []
        }
        pages = everyone
        index = place(in: everyone)
    }

    /// Nil past either end.
    func step(_ by: Int) -> CodexPage? {
        guard let index, pages.indices.contains(index + by) else { return nil }
        return pages[index + by]
    }
}

extension AgentsBrowse {
    /// A build opened from the Codex pages the owned agents drawn there; the rest of that deck opens kits.
    init(opening agent: AgentID, from deck: CodexDeck, uid: GameUID?) {
        let order: [AgentID] = deck.order.compactMap { target in
            guard case .build(let id) = target else { return nil }
            return id
        }
        self.init(opening: agent, order: order, uid: uid)
    }
}

extension CodexDeck {
    func band(returningTo shown: CodexPage, from opening: CodexDeckTarget, catalog: PublicCatalog,
              ledger: Bool, marks: UnobservedScrollMarks) -> String? {
        func page(_ target: CodexDeckTarget?) -> CodexPage? {
            switch (category, target) {
            case (.agents, .build(let id)):
                catalog.agent(id).map { CodexPage($0) }
            case (.agents, .route(.agentKit(let name))):
                CodexPage(.agentKit(name: name), in: catalog)
            case (.bangboos, .route(.bangboo(let name))):
                CodexPage(.bangboo(name: name), in: catalog)
            default:
                nil
            }
        }
        guard let opened = page(opening), !shown.matches(opened) else { return nil }
        return marks.bandToReveal(in: sections, ledger: ledger) { card in
            page(targets[card.id])?.matches(shown) == true
        }
    }
}
