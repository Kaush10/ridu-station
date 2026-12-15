#if os(iOS)
import Foundation
import Observation
import StoreKit

@MainActor @Observable public final class StationIconStore {
    enum Status: Equatable {
        case idle, pending, unavailable, unverified, failed, restored, nothingToRestore, unlocked, revoked
    }

    static let shared = StationIconStore()
    private static let productID = "com.kaush.ridustation.icons"
    private var product: Product?
    private var access = Access()
    private(set) var busy = false
    var owned: Bool { access.owned }
    var status: Status { access.status }
    var displayPrice: String? { product?.displayPrice }

    private init() {}

    // Static initialization installs exactly one listener, independent of the settings sheet's lifetime.
    private static let listener = Task {
        for await result in Transaction.updates {
            await shared.receive(result)
        }
    }

    public static func start() {
        guard !StationIcon.collection.isEmpty else { return }
        _ = listener
        Task { if !shared.busy { await shared.refresh() } }
    }

    func load() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        await refresh()
        guard !Task.isCancelled else { return }
        let products = try? await Product.products(for: [Self.productID])
        guard !Task.isCancelled else { return }
        product = products?.first { $0.id == Self.productID && $0.type == .nonConsumable }
        if product == nil, !owned, status == .idle { access.status = .unavailable }
    }

    func purchase() async {
        guard !busy, !owned else { return }
        guard let product else {
            access.status = .unavailable
            return
        }
        await perform {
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
        await perform {
            try await AppStore.sync()
            await self.refresh(restoring: true)
            return nil
        }
    }

    private func perform(_ action: () async throws -> Status?) async {
        busy = true
        defer { busy = false }
        access.status = .idle
        let revision = access.begin()
        do {
            if let result = try await action(), revision == access.revision { access.status = result }
        } catch is CancellationError {
        } catch StoreKitError.userCancelled {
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
        }
    }

    struct Access {
        enum Entitlement { case none, active(Date), revoked(Date), unverified }

        private(set) var owned = false
        var status = Status.idle
        private(set) var revision = 0
        private var latestSignature: Date?

        mutating func begin() -> Int {
            revision += 1
            return revision
        }

        // The listener can deliver a refund while a purchase sheet or entitlement read is suspended.
        mutating func update(revoked: Bool, signed: Date) {
            if let latestSignature, signed < latestSignature || (signed == latestSignature && !revoked) { return }
            latestSignature = signed
            revision += 1
            owned = !revoked
            status = revoked ? .revoked : .unlocked
        }

        mutating func refresh(_ entitlement: Entitlement, revision: Int, restoring: Bool = false) {
            guard self.revision == revision else { return }
            switch entitlement {
            case .active(let signed):
                if let latestSignature, signed < latestSignature { return }
                latestSignature = signed
                owned = true
                status = restoring ? .restored : .idle
            case .revoked(let signed):
                if let latestSignature, signed < latestSignature { return }
                latestSignature = signed
                owned = false
                status = .revoked
            case .unverified:
                owned = false
                status = .unverified
            case .none:
                if restoring { status = .nothingToRestore }
                else if owned || status == .revoked { status = .revoked }
                else if status != .pending { status = .idle }
                owned = false
            }
        }
    }
}
#endif
