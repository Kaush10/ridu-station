#if RIDU_PAID_PASS && os(iOS)
import Foundation
import Observation
import StoreKit
import StationCore
import UIKit

nonisolated enum StationIconOffer: Hashable, Sendable, CaseIterable {
    case pack(StationIconPack), supporter
    case collection(StationCollection), pass, upgrade

    static var offered: [Self] { StationCollection.allCases.map(Self.collection) + [.pass, .upgrade] }
    static var allCases: [Self] { offered + StationIconPack.allCases.map(Self.pack) + [.supporter] }

    var productID: String {
        switch self {
        case .pack(let pack): pack.productID
        case .supporter: StationCraft.supporter
        case .collection(let collection): collection.productID
        case .pass: StationCraft.pass
        case .upgrade: StationCraft.upgrade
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
        case .supporter, .pass, .upgrade: store.craft.hasPass ? store.unlockedPacks.subtracting(owned) : nil
        case .collection(let item): store.craft.collections.contains(item) ? store.unlockedPacks.subtracting(owned) : nil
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
    var craft: StationCraft { access.craft }
    var shareSkinsUnlocked: Bool { craft.collections.contains(.skins) }
    var bestOffer: StationIconOffer? {
        let prices = products.reduce(into: [String: Decimal]()) { $0[$1.key.productID] = $1.value.price }
        let id = craft.bestOffer(prices: prices)
        return StationIconOffer.offered.first { $0.productID == id }
    }

    var remainingPrice: String? {
        let items = craft.remaining.compactMap { products[.collection($0)] }
        guard items.count == craft.remaining.count, let product = items.first else { return nil }
        return items.reduce(Decimal.zero) { $0 + $1.price }.formatted(product.priceFormatStyle)
    }

    var savings: String? {
        guard let bestOffer, let product = products[bestOffer] else { return nil }
        let total = craft.remaining.compactMap { products[.collection($0)]?.price }.reduce(0, +)
        return (total - product.price).formatted(product.priceFormatStyle)
    }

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
            return switch offer {
            case .collection(.icons), .collection(.frames): "$4.99"
            case .collection(.skins): "$3.99"
            case .collection(.finishes), .pack: "$2.99"
            case .pass: "$11.99"
            case .upgrade: "$6.99"
            case .supporter: "$19.99"
            }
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
        return true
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
        guard !busy else { return }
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
        let loaded = try? await Product.products(for: StationIconOffer.offered.map(\.productID))
        guard !Task.isCancelled else { return }
        if let loaded {
            let iconsAvailable = self !== Self.shared || !StationIcon.collection.isEmpty
            products = StationIconOffer.offered.reduce(into: [:]) { products, offer in
                if !iconsAvailable && [.collection(.icons), .pass, .upgrade].contains(offer) { return }
                products[offer] = loaded.first { $0.id == offer.productID && $0.type == .nonConsumable }
            }
        }
        if loaded == nil || products.isEmpty, !craft.hasPass, status == .idle { access.status = .unavailable }
    }

    func purchase(_ offer: StationIconOffer) async {
        guard !busy, !access.covers(offer) else { return }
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
        if offer == .upgrade || offer == .pass {
            guard bestOffer == offer else { return }
        }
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
        guard !busy else { return }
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
        publish()
    }

    private func publish() {
        guard self === Self.shared, Self.observesPurchases else { return }
        do { try WidgetLibrary().publish(access.verified) }
        catch { StationLog.record(.store(.widgetSnapshotWriteFailed)) }
    }

    private func receive(_ result: VerificationResult<Transaction>) async {
        let id = result.unsafePayloadValue.productID
        guard Access.productIDs.contains(id) else { return }
        access.update(Access.Entitlement(result), for: id)
        guard case .verified(let transaction) = result else { return }
        publish()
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

        static let originalProductID = StationCollection.icons.productID
        static let productIDs = StationCraft.products

        var status = Status.idle
        var pendingOffer: StationIconOffer?
        private var records: [String: Record] = [:]
        private var revision = 0
        private var read = 0

        var verified: Set<String> { Set(records.keys.filter(active)) }
        var craft: StationCraft { StationCraft(verified: verified) }
        var supporter: Bool { active(StationCraft.supporter) }

        var unlockedPacks: Set<StationIconPack> {
            craft.collections.contains(.icons) ? Set(StationIconPack.allCases) : []
        }

        var refundedPacks: Set<StationIconPack> {
            guard unlockedPacks.isEmpty else { return [] }
            let ids = StationCraft.packs + [StationCraft.supporter, Self.originalProductID, StationCraft.pass, StationCraft.upgrade]
            return ids.contains(where: revoked) ? Set(StationIconPack.allCases) : []
        }

        var unverified: Bool {
            !craft.hasPass && records.values.contains { if case .unverified = $0.entitlement { true } else { false } }
        }

        func covers(_ offer: StationIconOffer) -> Bool {
            switch offer {
            case .pack(let pack): unlockedPacks.contains(pack)
            case .supporter, .pass, .upgrade: craft.hasPass
            case .collection(let item): craft.collections.contains(item)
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
            if case .unverified = entitlement, craft.hasPass || active(productID) { return }
            guard apply(entitlement, to: productID) else { return }
            revision += 1
            records[productID]?.revision = revision
            settlePending()
            switch entitlement {
            case .active: status = .unlocked
            case .unverified: status = .unverified
            // Losing one purchase changes nothing while another still covers its packs.
            case .revoked where !refundedPacks.isEmpty || !craft.hasPass && !StationCraft.packs.contains(productID): status = .revoked
            case .revoked, .missing: break
            }
        }

        /// Applies one read of every entitlement, except for products that changed while it ran.
        mutating func refresh(_ entitlements: [String: Entitlement], revision: Int, restoring: Bool = false) {
            guard read == revision else { return }
            let before = craft.collections
            let overtaken = updated(nil, since: revision)
            for (id, entitlement) in entitlements where records[id, default: Record()].revision < revision {
                apply(entitlement, to: id)
            }
            if restoring { pendingOffer = nil }
            settlePending()
            if restoring {
                status = if !craft.collections.isSubset(of: before) { .restored }
                    else if unverified { .unverified }
                    else if !craft.collections.isEmpty { .restored }
                    else if !refundedPacks.isEmpty { .revoked }
                    else { .nothingToRestore }
            } else if !overtaken {
                status = if unverified { .unverified }
                    else if !before.isSubset(of: craft.collections) { .revoked }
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
