import Foundation

nonisolated enum CodexDrawerFixture {
    static var board: String? {
        #if DEBUG
        if let state = StationStateFixture.current { return state.drawerBoard }
        guard ProcessInfo.processInfo.arguments.contains("-PublicFixture") else { return nil }
        return UserDefaults.standard.string(forKey: "CodexDrawerBoard")
        #else
        return nil
        #endif
    }

    static func matches(_ id: String) -> Bool { board == id }

    static var opensFull: Bool {
        guard let board else { return false }
        return ["06.3", "06.3b", "06.4", "06.4b", "06.5", "06.5b", "06.6b", "06.8", "06.8b", "06.9",
                "07.2", "07.4", "07.6", "08.11"].contains(board)
    }
}
