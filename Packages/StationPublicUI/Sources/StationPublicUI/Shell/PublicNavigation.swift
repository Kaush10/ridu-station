import Observation
import StationDesignKit
import SwiftUI

@Observable
public final class PublicNavigation {
    private var detents: [PublicRoot: HeadDetent] = [:]
    private var sheets: [PublicRoot: PublicSheetRoute] = [:]
    private var extras: [PublicRoot: [String: String]] = [:]

    public init() {}

    public func open(_ link: PublicLink) {
        if let detent = link.detent { detents[link.root] = detent }
        sheets[link.root] = link.sheet
        extras[link.root] = link.extras
    }

    /// The opening link's other keys, for a root that keeps more state than a detent and a sheet.
    public func extras(of root: PublicRoot) -> [String: String] { extras[root] ?? [:] }

    public func detent(of root: PublicRoot) -> HeadDetent { detents[root] ?? .compact }

    public func setDetent(_ detent: HeadDetent, of root: PublicRoot) {
        detents[root] = detent
    }

    func detentBinding(for root: PublicRoot) -> Binding<HeadDetent> {
        Binding(get: { self.detent(of: root) }, set: { self.setDetent($0, of: root) })
    }

    public func sheet(of root: PublicRoot) -> PublicSheetRoute? { sheets[root] }

    public func present(_ sheet: PublicSheetRoute?, on root: PublicRoot) {
        sheets[root] = sheet
    }

    public func sheet(of root: PublicRoot, where shows: @escaping (PublicSheetRoute) -> Bool) -> Binding<PublicSheetRoute?> {
        Binding(get: { self.sheets[root].flatMap { shows($0) ? $0 : nil } },
                set: { self.sheets[root] = $0 })
    }
}
