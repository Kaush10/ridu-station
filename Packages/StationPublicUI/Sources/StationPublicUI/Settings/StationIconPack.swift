#if RIDU_PAID_PASS && os(iOS)
import Foundation

/// Pack membership is part of the purchase. Never move a released icon between products.
nonisolated enum StationIconPack: String, CaseIterable, Hashable, Sendable, Identifiable {
    case studio, signal, arcade, orbit, clubs, optics, fauna
    case ink = "print"

    var id: String { rawValue }
    var productID: String { "com.kaush.ridustation.icons." + rawValue }
    var title: String {
        switch self {
        case .clubs: "Emblems"
        case .ink: "In Print"
        default: rawValue.capitalized
        }
    }

    var ids: [String] {
        let numbers: [Int] = switch self {
        case .studio: [4, 34, 81, 68]
        case .signal: [5, 6, 7, 42, 45, 75]
        case .arcade: [21, 14, 16, 30, 58]
        case .orbit: [61, 63, 70, 64, 109, 110]
        case .clubs: [54, 51, 52, 55]
        case .optics: [8, 46, 76]
        case .ink: [89, 92, 93, 96]
        case .fauna: [103, 100, 104]
        }
        return numbers.map { "Station" + ($0 < 10 ? "0" : "") + String($0) }
    }

    static let membership = Dictionary(allCases.flatMap { pack in
        pack.ids.map { ($0, pack) }
    }, uniquingKeysWith: { first, _ in first })
}

extension StationIconPack {
    @MainActor var icons: [StationIcon] {
        ids.compactMap { id in StationIcon.collection.first { $0.id == id } }
    }
}
#endif
