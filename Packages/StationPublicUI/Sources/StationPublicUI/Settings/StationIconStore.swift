#if os(iOS)
import Foundation
import Observation
import StoreKit
import UIKit

nonisolated enum StationIconOffer: Hashable, Sendable, CaseIterable {
    case pack(StationIconPack), supporter

    static var allCases: [Self] { StationIconPack.allCases.map(Self.pack) + [.supporter] }

    var productID: String {
        switch self {
        case .pack(let pack): pack.productID
        case .supporter: "com.kaush.ridustation.icons.supporter"
        }
    }
}

/// An Ask to Buy request, saved so its approval can be celebrated after the sheet or the app reopens.
nonisolated struct StationIconRequest: RawRepresentable, Sendable {
    let offer: StationIconOffer
    /// What was unlocked when the request went out.
    let owned: Set<StationIconPack>

    init(offer: StationIconOffer, owned: Set<StationIconPack>) {
        self.offer = offer
        self.owned = owned
    }

    init?(rawValue: String) {
        let parts = rawValue.split(separator: ",").map(String.init)
        guard let offer = StationIconOffer.allCases.first(where: { $0.productID == parts.first }) else { return nil }
        self.init(offer: offer, owned: Set(parts.dropFirst().compactMap(StationIconPack.init(rawValue:))))
    }

    var rawValue: String { ([offer.productID] + owned.map(\.rawValue).sorted()).joined(separator: ",") }

    /// The packs an approval added, or nil while the request is still open.
    @MainActor func approvedPacks(in store: StationIconStore) -> Set<StationIconPack>? {
        switch offer {
        case .pack(let pack): store.owns(pack) ? [pack] : nil
        case .supporter: store.supporter ? store.unlockedPacks.subtracting(owned) : nil
        }
    }
}

@MainActor @Observable public final class StationIconStore {
    /// How the last request ended. Read ownership from `supporter`, `unlockedPacks` or `owns`.
    enum Status: Equatable {
        case idle, pending, unavailable, unverified, failed, restored, nothingToRestore, unlocked, revoked
    }

    static let shared = StationIconStore()
    #if DEBUG
    private(set) var devicePreview = false

    /// The development app opts in at launch. Separate StoreKit and Lab stores keep their own access rules.
    public static func enableLocalIconPreview() {
        shared.devicePreview = true
    }
    #else
    var devicePreview: Bool { false }
    #endif

    func canInstall(_ icon: StationIcon) -> Bool {
        owns(icon) || (devicePreview && icon.pack != nil && StationIcon.collection.contains(icon))
    }

    private var products: [StationIconOffer: Product] = [:]
    private var access = Access()
    enum Operation { case load, purchase, restore }
    private(set) var operation: Operation?
    var busy: Bool { operation != nil }
    /// Outlives the sheet that asked. A deep link can close it before iOS answers.
    private(set) var installing = false
    private(set) var resetCount = 0
    private var resetting = false
    var status: Status { access.status }
    /// Everyone who bought the original all-icons unlock counts as a Supporter.
    var supporter: Bool { access.supporter }
    var unlockedPacks: Set<StationIconPack> { access.unlockedPacks }
    /// Packs that a signed refund locked again.
    var refundedPacks: Set<StationIconPack> { access.refundedPacks }
    var refunded: Bool { !refundedPacks.isEmpty }
    /// The request waiting for Ask to Buy approval.
    var pendingOffer: StationIconOffer? { access.pendingOffer }

    func owns(_ pack: StationIconPack) -> Bool { unlockedPacks.contains(pack) }
    /// Only Wake is free. Any other icon without a pack stays locked.
    func owns(_ icon: StationIcon) -> Bool { icon.pack.map(owns) ?? (icon.alternateName == nil) }

    func displayPrice(for offer: StationIconOffer) -> String? {
        #if DEBUG || TESTFLIGHT
        if let ceremonyLab {
            guard ceremonyLab.price != nil else { return nil }
            return offer == .supporter ? "$19.99" : "$2.99"
        }
        #endif
        return products[offer]?.displayPrice
    }

    var canMakePayments: Bool {
        #if DEBUG || TESTFLIGHT
        if let ceremonyLab { return ceremonyLab.canMakePayments }
        #endif
        return AppStore.canMakePayments
    }

    var installedIcon: String? {
        #if DEBUG || TESTFLIGHT
        if ceremonyLab != nil { return ceremonyLabIcon }
        #endif
        return UIApplication.shared.alternateIconName
    }

    // The app uses `shared`. Tests make their own to start from a fresh launch.
    init() {}

    #if DEBUG || TESTFLIGHT
    @ObservationIgnored private var ceremonyLab: CeremonyLabIconScript?
    @ObservationIgnored private var ceremonyLabIcon: String?
    /// What the scripted Apple Account has bought.
    @ObservationIgnored private var ceremonyLabAccount: [StationIconOffer] = []

    /// A store that answers from `script`. It never reaches StoreKit or the Home Screen icon.
    /// It opens with `packs` owned. Without them, the scripted account is a Supporter’s.
    init(ceremonyLab script: CeremonyLabIconScript, packs: Set<StationIconPack> = []) {
        ceremonyLab = script
        let owned = packs.map(StationIconOffer.pack)
        ceremonyLabAccount = owned.isEmpty ? [.supporter] : owned
        ceremonyLabUnlock(script.status == .unlocked ? ceremonyLabAccount : owned, signed: .distantPast)
        switch script.status {
        case .unlocked: break
        case .pending:
            access.pendingOffer = .supporter
            access.status = .pending
        case .revoked: access.update(.revoked(.distantPast), for: StationIconOffer.supporter.productID)
        case .unverified: access.update(.unverified, for: StationIconOffer.supporter.productID)
        default: access.status = script.status
        }
    }

    private func ceremonyLabAnswer(_ answer: Status, for offers: [StationIconOffer]) async throws -> Status? {
        try await Task.sleep(for: .seconds(1.2))
        guard answer == .unlocked || answer == .restored else { return answer }
        ceremonyLabUnlock(offers, signed: .now, restoring: answer == .restored)
        return nil
    }

    private func ceremonyLabUnlock(_ offers: [StationIconOffer], signed: Date, restoring: Bool = false) {
        let entitlements = offers.reduce(into: [:]) { $0[$1.productID] = Access.Entitlement.active(signed) }
        access.refresh(entitlements, revision: access.begin(), restoring: restoring)
    }
    #endif

    // Static initialization installs exactly one listener, independent of the settings sheet's lifetime.
    private static let listener = Task {
        for await result in Transaction.updates {
            await shared.receive(result)
        }
    }

    // Hosted StoreKit tests create their own stores. Their simulated refunds must never reset the Home Screen.
    private static var observesPurchases: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return false }
        #endif
        return !shared.devicePreview && !StationIcon.collection.isEmpty
    }

    public static func start() {
        guard observesPurchases else { return }
        _ = listener
    }

    public static func becameActive() async {
        guard observesPurchases, !shared.busy else { return }
        await shared.refresh()
        await shared.resetRefundedIcon()
    }

    // A missing entitlement alone can mean a different Apple Account. Only a signed
    // revocation is evidence that iOS should return an installed alternate to Wake.
    private func resetRefundedIcon() async {
        let app = UIApplication.shared
        guard !resetting, app.applicationState == .active, app.supportsAlternateIcons,
              let pack = StationIcon.collection.first(where: { $0.alternateName == app.alternateIconName })?.pack,
              refundedPacks.contains(pack) else { return }
        resetting = true
        defer { resetting = false }
        do {
            try await app.setAlternateIconName(nil)
            resetCount += 1
        } catch {
            // Keep the installed indicator truthful. Retry next time the app becomes active.
        }
    }

    func load() async {
        guard !devicePreview, !busy else { return }
        operation = .load
        defer { operation = nil }
        #if DEBUG || TESTFLIGHT
        if let ceremonyLab {
            _ = try? await ceremonyLabAnswer(ceremonyLab.check, for: ceremonyLabAccount)
            return
        }
        #endif
        await refresh()
        guard !Task.isCancelled else { return }
        let loaded = try? await Product.products(for: StationIconOffer.allCases.map(\.productID))
        guard !Task.isCancelled else { return }
        if let loaded {
            products = StationIconOffer.allCases.reduce(into: [:]) { products, offer in
                products[offer] = loaded.first { $0.id == offer.productID && $0.type == .nonConsumable }
            }
        }
        if products.isEmpty, !supporter, status == .idle { access.status = .unavailable }
    }

    func purchase(_ offer: StationIconOffer) async {
        guard !devicePreview, !busy, !access.covers(offer) else { return }
        // A pack and Supporter overlap, so any unsettled request holds every purchase.
        guard pendingOffer == nil else {
            access.status = .pending
            return
        }
        guard !access.unverified else {
            access.status = .unverified
            return
        }
        guard canMakePayments, displayPrice(for: offer) != nil else {
            access.status = .unavailable
            return
        }
        #if DEBUG || TESTFLIGHT
        if let ceremonyLab {
            await perform(.purchase, of: offer) {
                try await self.ceremonyLabAnswer(ceremonyLab.purchase, for: [offer])
            }
            return
        }
        #endif
        guard let product = products[offer] else { return }
        await perform(.purchase, of: offer) {
            switch try await product.purchase() {
            case .success(let result): await self.receive(result)
            case .pending: return .pending
            case .userCancelled: return .idle
            @unknown default: return .failed
            }
            return nil
        }
    }

    func restore() async {
        guard !devicePreview, !busy else { return }
        #if DEBUG || TESTFLIGHT
        if let ceremonyLab {
            await perform(.restore) {
                try await self.ceremonyLabAnswer(ceremonyLab.restore, for: self.ceremonyLabAccount)
            }
            return
        }
        #endif
        await perform(.restore) {
            try await AppStore.sync()
            await self.refresh(restoring: true)
            return nil
        }
    }

    /// Asks iOS for an icon, one change at a time. Read `installedIcon` for what it did.
    func install(_ icon: StationIcon) async {
        guard canInstall(icon), !installing else { return }
        installing = true
        defer { installing = false }
        #if DEBUG || TESTFLIGHT
        if ceremonyLab != nil {
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled else { return }
            ceremonyLabIcon = icon.alternateName
            return
        }
        #endif
        try? await UIApplication.shared.setAlternateIconName(icon.alternateName)
        // A refund can land while iOS is changing the icon.
        await resetRefundedIcon()
    }

    private func perform(_ kind: Operation, of offer: StationIconOffer? = nil,
                         _ action: () async throws -> Status?) async {
        operation = kind
        defer { operation = nil }
        access.status = .idle
        let revision = access.begin()
        let outcome: Status?
        do {
            outcome = try await action()
        } catch is CancellationError, StoreKitError.userCancelled {
            // Nothing was answered, so an earlier result can't stand in for this one.
            outcome = pendingOffer != nil ? .pending : access.unverified ? .unverified : .idle
        } catch {
            outcome = .failed
        }
        // A transaction that arrived in the meantime is the better answer.
        guard let outcome, !access.updated(offer, since: revision) else { return }
        if outcome == .pending, let offer { access.pendingOffer = offer }
        access.status = outcome
    }

    private func refresh(restoring: Bool = false) async {
        let revision = access.begin()
        var entitlements: [String: Access.Entitlement] = [:]
        for await result in Transaction.currentEntitlements {
            let id = result.unsafePayloadValue.productID
            guard Access.productIDs.contains(id) else { continue }
            if case .active = entitlements[id] { continue }
            entitlements[id] = Access.Entitlement(result)
        }
        for id in Access.productIDs where entitlements[id] == nil {
            entitlements[id] = .missing
            if let latest = await Transaction.latest(for: id), case .revoked(let signed) = Access.Entitlement(latest) {
                entitlements[id] = .revoked(signed)
            }
        }
        guard !Task.isCancelled else { return }
        access.refresh(entitlements, revision: revision, restoring: restoring)
    }

    private func receive(_ result: VerificationResult<Transaction>) async {
        let id = result.unsafePayloadValue.productID
        guard Access.productIDs.contains(id) else { return }
        access.update(Access.Entitlement(result), for: id)
        guard case .verified(let transaction) = result else { return }
        await transaction.finish()
        await resetRefundedIcon()
    }

    struct Access {
        enum Entitlement {
            case missing, active(Date), revoked(Date), unverified

            init(_ result: VerificationResult<Transaction>) {
                guard case .verified(let transaction) = result, transaction.productType == .nonConsumable else {
                    self = .unverified
                    return
                }
                let signed = transaction.signedDate
                self = transaction.revocationDate == nil ? .active(signed) : .revoked(signed)
            }
        }

        private struct Record {
            var entitlement = Entitlement.missing
            /// The newest signature seen. It outlives a missing entitlement, so an old transaction can't return.
            var signed = Date.distantPast
            /// When a purchase, approval or refund last changed this product.
            var revision = 0
        }

        /// The original all-icons unlock. It's no longer sold, but it still unlocks everything.
        static let originalProductID = "com.kaush.ridustation.icons"
        static let productIDs = StationIconOffer.allCases.map(\.productID) + [originalProductID]

        var status = Status.idle
        var pendingOffer: StationIconOffer?
        private var records: [String: Record] = [:]
        private var revision = 0
        private var read = 0

        var supporter: Bool { active(StationIconOffer.supporter.productID) || active(Self.originalProductID) }

        var unlockedPacks: Set<StationIconPack> {
            Set(StationIconPack.allCases.filter { supporter || active($0.productID) })
        }

        var refundedPacks: Set<StationIconPack> {
            let all = revoked(StationIconOffer.supporter.productID) || revoked(Self.originalProductID)
            return Set(StationIconPack.allCases.filter { all || revoked($0.productID) }).subtracting(unlockedPacks)
        }

        var unverified: Bool {
            !supporter && records.values.contains { if case .unverified = $0.entitlement { true } else { false } }
        }

        func covers(_ offer: StationIconOffer) -> Bool {
            switch offer {
            case .pack(let pack): unlockedPacks.contains(pack)
            case .supporter: supporter
            }
        }

        mutating func begin() -> Int {
            revision += 1
            read = revision
            return revision
        }

        /// Whether a transaction for `offer`, or for any product without one, arrived after `revision`.
        func updated(_ offer: StationIconOffer?, since revision: Int) -> Bool {
            records.contains { id, record in
                record.revision > revision && (offer == nil || offer?.productID == id)
            }
        }

        // The listener can deliver a refund while a purchase sheet or entitlement read is suspended.
        mutating func update(_ entitlement: Entitlement, for productID: String) {
            if case .unverified = entitlement, supporter || active(productID) { return }
            guard apply(entitlement, to: productID) else { return }
            revision += 1
            records[productID]?.revision = revision
            settlePending()
            switch entitlement {
            case .active: status = .unlocked
            case .unverified: status = .unverified
            // Losing one purchase changes nothing while another still covers its packs.
            case .revoked where !refundedPacks.isEmpty: status = .revoked
            case .revoked, .missing: break
            }
        }

        /// Applies one read of every entitlement, except for products that changed while it ran.
        mutating func refresh(_ entitlements: [String: Entitlement], revision: Int, restoring: Bool = false) {
            guard read == revision else { return }
            let before = unlockedPacks
            let overtaken = updated(nil, since: revision)
            for (id, entitlement) in entitlements where records[id, default: Record()].revision < revision {
                apply(entitlement, to: id)
            }
            if restoring { pendingOffer = nil }
            settlePending()
            if restoring {
                status = if !unlockedPacks.isSubset(of: before) { .restored }
                    else if unverified { .unverified }
                    else if !unlockedPacks.isEmpty { .restored }
                    else if !refundedPacks.isEmpty { .revoked }
                    else { .nothingToRestore }
            } else if !overtaken {
                status = if unverified { .unverified }
                    else if !before.isSubset(of: unlockedPacks) { .revoked }
                    else if pendingOffer != nil { .pending }
                    else if !refundedPacks.isEmpty { .revoked }
                    else { .idle }
            }
        }

        private mutating func settlePending() {
            if let pendingOffer, covers(pendingOffer) { self.pendingOffer = nil }
        }

        /// Returns false for a transaction older than one already seen. A refund wins a tie.
        @discardableResult
        private mutating func apply(_ entitlement: Entitlement, to productID: String) -> Bool {
            var record = records[productID, default: Record()]
            switch entitlement {
            case .active(let signed):
                guard signed > record.signed || (signed == record.signed && !revoked(productID)) else { return false }
                record.signed = signed
            case .revoked(let signed):
                guard signed >= record.signed else { return false }
                record.signed = signed
            case .missing, .unverified: break
            }
            record.entitlement = entitlement
            records[productID] = record
            return true
        }

        private func active(_ productID: String) -> Bool {
            if case .active = records[productID]?.entitlement { true } else { false }
        }

        private func revoked(_ productID: String) -> Bool {
            if case .revoked = records[productID]?.entitlement { true } else { false }
        }
    }
}
#endif
