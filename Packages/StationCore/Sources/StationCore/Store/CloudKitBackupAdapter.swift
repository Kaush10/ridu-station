import Foundation

public struct CloudKitBackupAdapter: BackupSyncAdapter {
    public enum Capability: Hashable, Sendable {
        case noEntitlement
        case entitledBuild

        public static var current: Capability {
            let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
            return Capability(provisioningProfile: profile.flatMap { try? Data(contentsOf: $0) })
        }

        public init(provisioningProfile: Data?) {
            guard let profile = provisioningProfile,
                  let start = profile.range(of: Data("<?xml".utf8)),
                  let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
                  let plist = try? PropertyListSerialization.propertyList(from: profile[start.lowerBound..<end.upperBound],
                                                                          format: nil) as? [String: Any],
                  let entitlements = plist["Entitlements"] as? [String: Any]
            else {
                self = .noEntitlement
                return
            }
            switch entitlements["com.apple.developer.icloud-services"] {
            case let services as [String] where services.contains("CloudKit"): self = .entitledBuild
            case let service as String where service == "*": self = .entitledBuild
            default: self = .noEntitlement
            }
        }
    }

    public let capability: Capability

    public init(capability: Capability = .current) {
        self.capability = capability
    }

    public var destination: BackupDestination { .cloudKit }

    public var availability: BackupAvailability { .unavailable(reason) }

    public func deliver(_ file: PublicBackupFile) async throws(BackupSyncError) -> BackupDelivery {
        throw .unavailable(reason)
    }

    public func lastBackup() async throws(BackupSyncError) -> BackupRecord? {
        throw .unavailable(reason)
    }

    private var reason: BackupUnavailableReason {
        switch capability {
        case .noEntitlement: .entitlementMissing
        case .entitledBuild: .notBuilt
        }
    }
}
