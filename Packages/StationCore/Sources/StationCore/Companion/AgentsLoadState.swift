/// A refresh keeps the last usable roster or build visible. Only a first read can replace kits.
public enum AgentsLoadState {
    public enum Source: Hashable, Sendable {
        case none, showcase, hoyolab
    }

    public enum Roster: Hashable, Sendable {
        case coldStart, unread, firstRead, emptyShowcase, emptyRoster, showcase, owned
        case failed(HoYoLABError)

        public init(source: Source, linked: Bool, reading: Bool, empty: Bool = false, error: HoYoLABError? = nil) {
            switch source {
            case .hoyolab: self = empty ? .emptyRoster : .owned
            case .showcase: self = empty ? .emptyShowcase : .showcase
            case .none:
                if let error, error != .cancelled, linked { self = .failed(error) }
                else if linked { self = reading ? .firstRead : .unread }
                else { self = empty ? .emptyShowcase : .coldStart }
            }
        }
    }

    public enum Build: Hashable, Sendable {
        case kit, reading
        case failed(HoYoLABError)
        case loaded(BuildGrade, engine: EquippedEngine?)

        public init(grade: BuildGrade?, engine: EquippedEngine?, error: HoYoLABError? = nil, reading: Bool = false) {
            if let grade { self = .loaded(grade, engine: engine) }
            else if let error, error != .cancelled { self = .failed(error) }
            else { self = reading ? .reading : .kit }
        }
    }
}
