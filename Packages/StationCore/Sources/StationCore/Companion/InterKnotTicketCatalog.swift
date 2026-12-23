import Foundation

public enum InterKnotTicketCatalog {
    public enum RightEdge: String, Sendable {
        case bleeds, flush
    }

    public struct Insets<Value: Hashable & Sendable>: Hashable, Sendable {
        public let top: Value
        public let left: Value
        public let bottom: Value
        public let right: Value
    }

    /// How a ticket fills its cutout. Every original prints the same body, so how far the art reaches past each side
    /// of it settles the rest.
    public struct Geometry: Hashable, Codable, Sendable {
        public static let bodySize = CGSize(width: 495, height: 296)
        static let padding = 2

        let reach: Insets<Int>

        public var bodyRect: CGRect {
            CGRect(origin: CGPoint(x: reach.left + Self.padding, y: reach.top + Self.padding), size: Self.bodySize)
        }

        public var imageSize: CGSize {
            CGSize(width: Self.bodySize.width + CGFloat(reach.left + reach.right + 2 * Self.padding),
                   height: Self.bodySize.height + CGFloat(reach.top + reach.bottom + 2 * Self.padding))
        }

        /// The first two pixels past the body are its own soft edge, not art.
        public var overhangPx: Insets<Int> {
            func overhang(_ distance: Int) -> Int { distance > 2 ? distance : 0 }
            return Insets(top: overhang(reach.top), left: overhang(reach.left),
                          bottom: overhang(reach.bottom), right: overhang(reach.right))
        }
    }

    public struct Ticket: Hashable, Codable, Sendable {
        public let stem: String
        public let month: Int
        public let geometry: Geometry
        public let sourceFile: String
        public let sourceImage: URL

        public var imageSize: CGSize { geometry.imageSize }
        public var bodyRect: CGRect { geometry.bodyRect }
        public var overhangPx: Insets<Int> { geometry.overhangPx }
        public var rightEdge: RightEdge { overhangPx.right > 0 ? .bleeds : .flush }
        public var fitWidthPt: Double { TodayPassSnapSpec().fitWidthPt }
        public var fitScale: Double { 0.6747 }
        public var fitBodyPt: CGSize { CGSize(width: fitWidthPt, height: 199.73) }
        public var overhangPtAtFit: Insets<Double> {
            func points(_ pixels: Int) -> Double { (Double(pixels) * fitScale * 10).rounded() / 10 }
            let pixels = overhangPx
            return Insets(top: points(pixels.top), left: points(pixels.left),
                          bottom: points(pixels.bottom), right: points(pixels.right))
        }

        init(stem: String, month: Int, geometry: Geometry, sourceFile: String, sourceImage: URL) {
            self.stem = stem
            self.month = month
            self.geometry = geometry
            self.sourceFile = sourceFile
            self.sourceImage = sourceImage
        }

        fileprivate init(_ stem: String, month: Int, top: Int, right: Int = 1, bottom: Int = 1, _ file: String,
                         at path: String) {
            self.init(stem: stem, month: month,
                      geometry: Geometry(reach: Insets(top: top, left: 1, bottom: bottom, right: right)),
                      sourceFile: file,
                      sourceImage: URL(string: "https://static.wikia.nocookie.net/zenless-zone-zero/images/\(path)/"
                                       + InterKnotTicketCatalog.filePrefix + file)!)
        }
    }

    static let filePrefix = "Inter-Knot_Membership_"

    /// Every ticket the wiki hosts, by month. Each month opens with the handoff manifest's pick, its newest edition.
    /// The Festival Edition came with Version 2.6 on February 6, 2026, so it takes its turns in February.
    public static let tickets: [Ticket] = [
        Ticket("ticket-01-alt", month: 1, top: 76, right: 17, "Ticket_January_2026.png", at: "e/e9"),
        Ticket("ticket-01", month: 1, top: 81, "Ticket_January.png", at: "0/02"),
        Ticket("ticket-02-alt", month: 2, top: 59, right: 20, "Ticket_February_2026.png", at: "3/38"),
        Ticket("ticket-02", month: 2, top: 87, right: 10, "Ticket_February.png", at: "9/9e"),
        Ticket("ticket-02-festival", month: 2, top: 67, right: 43, bottom: 28,
               "Festival_Edition_Ticket_2026.png", at: "d/dd"),
        Ticket("ticket-03-alt", month: 3, top: 49, right: 37, "Ticket_March_2026.png", at: "2/28"),
        Ticket("ticket-03", month: 3, top: 70, "Ticket_March.png", at: "d/d6"),
        Ticket("ticket-04-alt", month: 4, top: 74, right: 6, "Ticket_April_2026.png", at: "3/38"),
        Ticket("ticket-04", month: 4, top: 56, "Ticket_April.png", at: "f/f0"),
        Ticket("ticket-05-alt", month: 5, top: 63, right: 2, "Ticket_May_2026.png", at: "0/0c"),
        Ticket("ticket-05", month: 5, top: 32, right: 29, "Ticket_May.png", at: "c/cf"),
        Ticket("ticket-06-alt", month: 6, top: 77, "Ticket_June_2026.png", at: "e/e0"),
        Ticket("ticket-06", month: 6, top: 42, "Ticket_June.png", at: "c/ce"),
        Ticket("ticket-07-alt2", month: 7, top: 82, "Ticket_July_2026.png", at: "c/c3"),
        Ticket("ticket-07-alt", month: 7, top: 62, "Ticket_July_2025.png", at: "5/5c"),
        Ticket("ticket-07", month: 7, top: 26, right: 37, "Ticket_July.png", at: "b/b7"),
        Ticket("ticket-08-alt2", month: 8, top: 61, right: 4, "Ticket_August_2026.png", at: "b/b8"),
        Ticket("ticket-08-alt", month: 8, top: 40, "Ticket_August_2025.png", at: "b/bd"),
        Ticket("ticket-08", month: 8, top: 51, right: 43, "Ticket_August.png", at: "f/fd"),
        Ticket("ticket-09-alt2", month: 9, top: 51, right: 16, "Ticket_September_2026.png", at: "f/fc"),
        Ticket("ticket-09-alt", month: 9, top: 57, right: 29, "Ticket_September_2025.png", at: "c/cc"),
        Ticket("ticket-09", month: 9, top: 45, right: 34, "Ticket_September.png", at: "9/91"),
        Ticket("ticket-10-alt2", month: 10, top: 94, "Ticket_October_2026.png", at: "e/e9"),
        Ticket("ticket-10-alt", month: 10, top: 36, bottom: 5, "Ticket_October_2025.png", at: "e/eb"),
        Ticket("ticket-10", month: 10, top: 36, "Ticket_October.png", at: "c/c3"),
        Ticket("ticket-11-alt", month: 11, top: 81, right: 38, "Ticket_November_2025.png", at: "c/c9"),
        Ticket("ticket-11", month: 11, top: 21, "Ticket_November.png", at: "b/b4"),
        Ticket("ticket-12-alt", month: 12, top: 35, right: 8, "Ticket_December_2025.png", at: "0/0d"),
        Ticket("ticket-12", month: 12, top: 56, "Ticket_December.png", at: "c/c5"),
    ]

    private static let byMonth = Dictionary(grouping: tickets, by: \.month)

    /// The month's tickets in the order they take their turns.
    public static func tickets(forMonth month: Int) -> [Ticket] {
        byMonth[month] ?? []
    }

    /// The month's opening ticket.
    public static func ticket(forMonth month: Int) -> Ticket? {
        tickets(forMonth: month).first
    }

    /// The month's tickets take turns by day, the opening one on the 1st. `discovered` holds uploads newer than the
    /// catalog, which join after its own.
    public static func ticket(for day: GameDay, discovered: [Ticket] = []) -> Ticket {
        let turns = tickets(forMonth: day.month) + discovered
        return turns[(day.day - 1) % turns.count]
    }

    public static func ticket(at now: Date, clock: GameClock) -> Ticket {
        ticket(for: clock.day(containing: now))
    }
}

extension InterKnotTicketCatalog.Insets: Codable where Value: Codable {}
