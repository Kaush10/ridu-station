#if os(iOS)
import Foundation
import Observation
import StoreKit
import UIKit

@MainActor @Observable public final class StationIconStore {
    enum Status: Equatable {
        case idle, pending, unavailable, unverified, failed, restored, nothingToRestore, unlocked, revoked
    }

    static let shared = StationIconStore()
    private static let productID = "com.kaush.ridustation.icons"
    private var product: Product?
    private var access = Access()
    enum Operation { case load, purchase, restore }
    private(set) var operation: Operation?
    var busy: Bool { operation != nil }
    private(set) var resetCount = 0
    private var resetting = false
    var owned: Bool { access.owned }
    var refunded: Bool { access.verifiedRevocation }
    var status: Status { access.status }

    var displayPrice: String? {
        #if DEBUG || TESTFLIGHT
        if let ceremonyLab { return ceremonyLab.price }
        #endif
        return product?.displayPrice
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

    private init() {}

    #if DEBUG || TESTFLIGHT
    @ObservationIgnored private var ceremonyLab: CeremonyLabIconScript?
    @ObservationIgnored private var ceremonyLabIcon: String?

    /// A store that answers from `script`. It never reaches StoreKit or the Home Screen icon.
    init(ceremonyLab script: CeremonyLabIconScript) {
        ceremonyLab = script
        switch script.status {
        case .unlocked: access.refresh(.active(.distantPast), revision: access.begin())
        case .revoked: access.update(revoked: true, signed: .distantPast)
        default: access.status = script.status
        }
    }

    private func ceremonyLabAnswer(_ answer: Status) async throws -> Status? {
        try await Task.sleep(for: .seconds(1.2))
        guard answer == .unlocked || answer == .restored else { return answer }
        access.refresh(.active(.now), revision: access.begin(), restoring: answer == .restored)
        return nil
    }
    #endif

    // Static initialization installs exactly one listener, independent of the settings sheet's lifetime.
    private static let listener = Task {
        for await result in Transaction.updates {
            await shared.receive(result)
        }
    }

    public static func start() {
        guard !StationIcon.collection.isEmpty else { return }
        _ = listener
    }

    public static func becameActive() async {
        guard !StationIcon.collection.isEmpty, !shared.busy else { return }
        await shared.refresh()
        await shared.resetRefundedIcon()
    }

    // A missing entitlement alone can mean a different Apple Account. Only a signed
    // revocation is evidence that iOS should return an installed alternate to Wake.
    private func resetRefundedIcon() async {
        let app = UIApplication.shared
        guard access.verifiedRevocation, !resetting, app.applicationState == .active,
              app.supportsAlternateIcons, app.alternateIconName != nil else { return }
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
            _ = try? await ceremonyLabAnswer(ceremonyLab.check)
            return
        }
        #endif
        await refresh()
        guard !Task.isCancelled else { return }
        let products = try? await Product.products(for: [Self.productID])
        guard !Task.isCancelled else { return }
        product = products?.first { $0.id == Self.productID && $0.type == .nonConsumable }
        if product == nil, !owned, status == .idle { access.status = .unavailable }
    }

    func purchase() async {
        guard !busy, !owned, status != .pending, status != .unverified else { return }
        guard canMakePayments, displayPrice != nil else {
            access.status = .unavailable
            return
        }
        #if DEBUG || TESTFLIGHT
        if let ceremonyLab {
            await perform(.purchase) { try await self.ceremonyLabAnswer(ceremonyLab.purchase) }
            return
        }
        #endif
        guard let product else { return }
        await perform(.purchase) {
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
            await perform(.restore) { try await self.ceremonyLabAnswer(ceremonyLab.restore) }
            return
        }
        #endif
        await perform(.restore) {
            try await AppStore.sync()
            await self.refresh(restoring: true)
            return nil
        }
    }

    /// Asks iOS for an icon. Read `installedIcon` for what it did.
    func install(_ icon: String?) async {
        guard icon == nil || owned else { return }
        #if DEBUG || TESTFLIGHT
        if ceremonyLab != nil {
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled else { return }
            ceremonyLabIcon = icon
            return
        }
        #endif
        try? await UIApplication.shared.setAlternateIconName(icon)
        if icon != nil, refunded { await resetRefundedIcon() }
    }

    private func perform(_ kind: Operation, _ action: () async throws -> Status?) async {
        operation = kind
        defer { operation = nil }
        let previous = status
        access.status = .idle
        let revision = access.begin()
        do {
            if let result = try await action(), revision == access.revision { access.status = result }
        } catch is CancellationError {
            if revision == access.revision { access.status = previous }
        } catch StoreKitError.userCancelled {
            if revision == access.revision { access.status = previous }
        } catch {
            if revision == access.revision { access.status = .failed }
        }
    }

    private func refresh(restoring: Bool = false) async {
        let revision = access.begin()
        var entitlement = Access.Entitlement.none
        for await result in Transaction.currentEntitlements(for: Self.productID) {
            guard case .verified(let transaction) = result, transaction.productID == Self.productID,
                  transaction.productType == .nonConsumable else {
                entitlement = .unverified
                continue
            }
            if transaction.revocationDate == nil {
                entitlement = .active(transaction.signedDate)
                break
            }
            entitlement = .revoked(transaction.signedDate)
        }
        if case .none = entitlement,
           case .verified(let last) = await Transaction.latest(for: Self.productID),
           last.productID == Self.productID, last.productType == .nonConsumable, last.revocationDate != nil {
            entitlement = .revoked(last.signedDate)
        }
        guard !Task.isCancelled else { return }
        access.refresh(entitlement, revision: revision, restoring: restoring)
    }

    private func receive(_ result: VerificationResult<Transaction>) async {
        switch result {
        case .unverified(let transaction, _):
            if transaction.productID == Self.productID, !owned { access.status = .unverified }
        case .verified(let transaction):
            guard transaction.productID == Self.productID, transaction.productType == .nonConsumable else { return }
            access.update(revoked: transaction.revocationDate != nil, signed: transaction.signedDate)
            await transaction.finish()
            await resetRefundedIcon()
        }
    }

    struct Access {
        enum Entitlement { case none, active(Date), revoked(Date), unverified }

        private(set) var owned = false
        var status = Status.idle
        private(set) var revision = 0
        private var latestSignature: Date?
        private(set) var verifiedRevocation = false

        mutating func begin() -> Int {
            revision += 1
            return revision
        }

        // The listener can deliver a refund while a purchase sheet or entitlement read is suspended.
        mutating func update(revoked: Bool, signed: Date) {
            if let latestSignature, signed < latestSignature || (signed == latestSignature && !revoked) { return }
            latestSignature = signed
            revision += 1
            verifiedRevocation = revoked
            owned = !revoked
            status = revoked ? .revoked : .unlocked
        }

        mutating func refresh(_ entitlement: Entitlement, revision: Int, restoring: Bool = false) {
            guard self.revision == revision else { return }
            switch entitlement {
            case .active(let signed):
                if let latestSignature, signed < latestSignature || (signed == latestSignature && verifiedRevocation) { return }
                latestSignature = signed
                verifiedRevocation = false
                owned = true
                status = restoring ? .restored : .idle
            case .revoked(let signed):
                if let latestSignature, signed < latestSignature { return }
                latestSignature = signed
                verifiedRevocation = true
                owned = false
                status = .revoked
            case .unverified:
                verifiedRevocation = false
                owned = false
                status = .unverified
            case .none:
                verifiedRevocation = false
                if restoring { status = .nothingToRestore }
                else if owned || status == .revoked { status = .revoked }
                else if status != .pending { status = .idle }
                owned = false
            }
        }
    }
}
#endif
