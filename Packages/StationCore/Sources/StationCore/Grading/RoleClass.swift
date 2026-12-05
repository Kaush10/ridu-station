import Foundation

public enum RoleClass: String, Codable, CaseIterable, Sendable {
    case critDPS
    case anomaly
    case rupture
    case stun
    case supportBreakpoint
    case defense

    public var displayName: String {
        switch self {
        case .critDPS: "CRIT DPS"
        case .anomaly: "Anomaly"
        case .rupture: "Rupture"
        case .stun: "Stun"
        case .supportBreakpoint: "Support"
        case .defense: "Defense"
        }
    }
}
