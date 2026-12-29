import Foundation
import SwiftUI

struct SidebarLayout: Codable, Equatable {
    private struct CacheKey: Hashable {
        let ids: [String]
        let saved: Data
    }

    private static var decodeCache: [CacheKey: SidebarLayout] = [:]

    private(set) var order: [String] = []
    private(set) var hidden: Set<String> = []

    init(ids: [String], saved: Data = Data()) {
        if saved.isEmpty {
            order = ids
            return
        }
        let key = CacheKey(ids: ids, saved: saved)
        if let cached = Self.decodeCache[key] {
            self = cached
            return
        }
        if let previous = try? JSONDecoder().decode(Self.self, from: saved) {
            var remaining = Set(ids)
            order = previous.order.filter { remaining.remove($0) != nil }
            order += ids.filter(remaining.contains)
            hidden = previous.hidden.intersection(ids)
            if hidden.count == ids.count { hidden.removeAll() }
        } else {
            order = ids
        }
        if Self.decodeCache.count >= 16 { Self.decodeCache.removeAll(keepingCapacity: true) }
        Self.decodeCache[key] = self
    }

    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    func canToggle(_ id: String) -> Bool {
        hidden.contains(id) || order.count - hidden.count > 1
    }

    mutating func toggle(_ id: String) {
        guard order.contains(id), canToggle(id) else { return }
        if !hidden.insert(id).inserted { hidden.remove(id) }
    }

    mutating func move(from offsets: IndexSet, to destination: Int) {
        order.move(fromOffsets: offsets, toOffset: destination)
    }
}
