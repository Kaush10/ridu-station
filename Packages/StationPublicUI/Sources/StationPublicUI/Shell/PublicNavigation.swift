import Observation
import StationCore
import StationDesignKit
import SwiftUI

@Observable
public final class PublicNavigation {
    private enum SheetSlot: Hashable {
        case publicRoute(PublicSheetRoute)
        case companion(CodexSheetRoute)
        case settings
        #if DEBUG || TESTFLIGHT
        case ceremonyLab
        #endif
    }

    private var detents: [PublicRoot: HeadDetent] = [:]
    private var slots: [PublicRoot: SheetSlot] = [:]
    private var extras: [PublicRoot: [String: String]] = [:]
    /// Roots whose once-per-launch entry has played. A root's screen is rebuilt on every visit, so it can't keep this.
    @ObservationIgnored private var entered: Set<PublicRoot> = []
    var codexSearch = CodexSearchQuery(category: .bosses)
    @ObservationIgnored var codexPlaces: [CodexCategory: DeckPlace] = [:]

    let todayDeck: TodayDeckChoice

    public init() { todayDeck = TodayDeckChoice() }

    init(todayDeck: TodayDeckChoice) { self.todayDeck = todayDeck }

    func hasEntered(_ root: PublicRoot) -> Bool { entered.contains(root) }

    func markEntered(_ root: PublicRoot) { entered.insert(root) }

    public func open(_ link: PublicLink) {
        if link.root == .today {
            todayDeck.endVisit()
            if link.extras["deck"] == "battery" { todayDeck.show(.battery) }
            #if DEBUG
            if link.extras["deck"] == "pass" { todayDeck.show(.pass) }
            #endif
        }
        dropJump()
        if let detent = link.detent { detents[link.root] = detent }
        if link.showsSettings {
            slots[link.root] = .settings
        } else if let codex = link.codexSheet {
            slots[link.root] = .companion(codex)
        } else if let sheet = link.sheet {
            slots[link.root] = .publicRoute(sheet)
        } else {
            slots[link.root] = nil
        }
        extras[link.root] = link.extras
    }

    /// The opening link's other keys, for a root that keeps more state than a detent and a sheet.
    public func extras(of root: PublicRoot) -> [String: String] { extras[root] ?? [:] }

    public func detent(of root: PublicRoot) -> HeadDetent { detents[root] ?? .compact }

    public func setDetent(_ detent: HeadDetent, of root: PublicRoot) {
        // A head opened again takes back the jump still landing on it, even if it closes again before the landing.
        if detent != .compact, pendingJump?.root == root { dropJump() }
        detents[root] = detent
    }

    @ObservationIgnored private var pendingJump: (root: PublicRoot, wait: Task<Void, Never>)?

    /// A Top Drawer jump (Paper 08.14): the head settles to compact, and the sheet presents or the page switches once
    /// the head has landed, so the head never stays open over either. Reduce Motion fades the head and goes at once. A
    /// head opened again, a link or a sheet that arrives first, or leaving the root before it lands drops the jump, and
    /// `dropped` runs. Returns the wait, if there is one.
    @discardableResult
    func jump(from root: PublicRoot, reduceMotion: Bool, dropped: @escaping () -> Void = {},
              present: @escaping () -> Void) -> Task<Void, Never>? {
        dropJump()
        let landing = PublicMotion.headLanding(reduceMotion: reduceMotion)
        guard detent(of: root) != .compact, landing > 0 else {
            setDetent(.compact, of: root)
            present()
            return nil
        }
        setDetent(.compact, of: root)
        let wait = Task { [weak self] in
            try? await Task.sleep(for: .seconds(landing))
            guard let self, !Task.isCancelled else {
                dropped()
                return
            }
            pendingJump = nil
            guard detent(of: root) == .compact, slots[root] == nil else {
                dropped()
                return
            }
            present()
        }
        pendingJump = (root, wait)
        return wait
    }

    func dropJump(from root: PublicRoot? = nil) {
        if let root, pendingJump?.root != root { return }
        pendingJump?.wait.cancel()
        pendingJump = nil
    }

    func detentBinding(for root: PublicRoot) -> Binding<HeadDetent> {
        Binding(get: { self.detent(of: root) }, set: { self.setDetent($0, of: root) })
    }

    func hasSheet(on root: PublicRoot) -> Bool {
        slots[root] != nil
    }

    public func sheet(of root: PublicRoot) -> PublicSheetRoute? {
        if case .publicRoute(let route)? = slots[root] { return route }
        return nil
    }

    func takeWelcomePage(on root: PublicRoot) -> PublicAccountPage? {
        guard let page = sheet(of: root)?.accountPage, page == .signIn || page == .uid else { return nil }
        slots[root] = nil
        return page
    }

    public func codexSheet(of root: PublicRoot) -> CodexSheetRoute? {
        if case .companion(let route)? = slots[root] { return route }
        return nil
    }

    public func present(_ sheet: PublicSheetRoute?, on root: PublicRoot) {
        slots[root] = sheet.map(SheetSlot.publicRoute)
    }

    public func present(_ sheet: CodexSheetRoute?, on root: PublicRoot) {
        slots[root] = sheet.map(SheetSlot.companion)
    }

    /// Opens the Build drawer (Paper 04.1) for `agent` in place of whatever sheet `root` shows: one sheet at a time.
    /// The Agents and Codex roots host it.
    public func presentBuild(of agent: AgentID, tab: BuildTab = .overview, on root: PublicRoot) {
        present(.build(agent, tab), on: root)
    }

    public func isShowingSettings(of root: PublicRoot) -> Bool {
        slots[root] == .settings
    }

    public func presentSettings(on root: PublicRoot) {
        slots[root] = .settings
    }

    #if DEBUG || TESTFLIGHT
    func isShowingCeremonyLab(of root: PublicRoot) -> Bool {
        slots[root] == .ceremonyLab
    }

    func presentCeremonyLab(on root: PublicRoot) {
        slots[root] = .ceremonyLab
    }
    #endif

    func dismissShellDrawer(on root: PublicRoot) {
        switch slots[root] {
        case .settings:
            slots[root] = nil
        case .publicRoute(let route) where route.isAccount:
            slots[root] = nil
        #if DEBUG || TESTFLIGHT
        case .ceremonyLab:
            slots[root] = nil
        #endif
        default:
            break
        }
    }

    public func sheet(of root: PublicRoot, where shows: @escaping (PublicSheetRoute) -> Bool) -> Binding<PublicSheetRoute?> {
        Binding(
            get: { self.sheet(of: root).flatMap { shows($0) ? $0 : nil } },
            set: { next in
                if let next {
                    self.slots[root] = .publicRoute(next)
                } else if let existing = self.sheet(of: root), shows(existing) {
                    self.slots[root] = nil
                }
            }
        )
    }

    public func codexSheetBinding(of root: PublicRoot) -> Binding<CodexSheetRoute?> {
        Binding(
            get: { self.codexSheet(of: root) },
            set: { next in
                if let next {
                    self.slots[root] = .companion(next)
                } else if self.codexSheet(of: root) != nil {
                    self.slots[root] = nil
                }
            }
        )
    }
}
