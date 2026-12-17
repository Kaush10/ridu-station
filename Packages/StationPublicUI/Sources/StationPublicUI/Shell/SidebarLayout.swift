import Foundation
import SwiftUI

struct SidebarLayout: Codable, Equatable {
    private(set) var order: [String] = []
    private(set) var hidden: Set<String> = []

    init(ids: [String], saved: Data = Data()) {
        if !saved.isEmpty, let previous = try? JSONDecoder().decode(Self.self, from: saved) {
            var remaining = Set(ids)
            order = previous.order.filter { remaining.remove($0) != nil }
            order += ids.filter(remaining.contains)
            hidden = previous.hidden.intersection(ids)
            if hidden.count == ids.count { hidden.removeAll() }
        } else {
            order = ids
        }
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
