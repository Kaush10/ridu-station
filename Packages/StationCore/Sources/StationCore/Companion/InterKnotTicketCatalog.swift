import Foundation

public enum InterKnotTicketCatalog {
    public enum Design: String, Sendable {
        case year2025 = "2025"
        case year2026 = "2026"
    }

    public enum RightEdge: String, Sendable {
        case bleeds, flush
    }

    public struct Insets<Value: Hashable & Sendable>: Hashable, Sendable {
        public let top: Value
        public let left: Value
        public let bottom: Value
        public let right: Value
    }

    public struct Ticket: Hashable, Sendable {
        public let stem: String
        public let month: Int
        public let design: Design
        public let rightEdge: RightEdge
        public let imageSize: CGSize
        public let bodyRect: CGRect
        public let overhangPx: Insets<Int>
        public var fitWidthPt: Double { TodayPassSnapSpec().fitWidthPt }
        public let fitScale = 0.6747
        public var fitBodyPt: CGSize { CGSize(width: fitWidthPt, height: 199.73) }
        public let overhangPtAtFit: Insets<Double>
        public let sourceFile: String
        public let sourceImage: URL

        fileprivate init(_ stem: String, month: Int, design: Design, rightEdge: RightEdge,
                         imageSize: CGSize, bodyY: Int, top: Int, right: Int, fitTop: Double, fitRight: Double,
                         sourceFile: String, imagePath: String) {
            self.stem = stem
            self.month = month
            self.design = design
            self.rightEdge = rightEdge
            self.imageSize = imageSize
            bodyRect = CGRect(x: 3, y: bodyY, width: 495, height: 296)
            overhangPx = Insets(top: top, left: 0, bottom: 0, right: right)
            overhangPtAtFit = Insets(top: fitTop, left: 0, bottom: 0, right: fitRight)
            self.sourceFile = sourceFile
            sourceImage = URL(string: "https://static.wikia.nocookie.net/zenless-zone-zero/images/\(imagePath)/"
                              + "Inter-Knot_Membership_\(sourceFile)")!
        }
    }

    /// The handoff manifest's suggested pick for each game-day month.
    public static let tickets: [Ticket] = [
        Ticket("ticket-01-alt", month: 1, design: .year2026, rightEdge: .bleeds,
               imageSize: CGSize(width: 517, height: 377), bodyY: 78,
               top: 76, right: 17, fitTop: 51.3, fitRight: 11.5,
               sourceFile: "Ticket_January_2026.png", imagePath: "e/e9"),
        Ticket("ticket-02-alt", month: 2, design: .year2026, rightEdge: .bleeds,
               imageSize: CGSize(width: 520, height: 360), bodyY: 61,
               top: 59, right: 20, fitTop: 39.8, fitRight: 13.5,
               sourceFile: "Ticket_February_2026.png", imagePath: "3/38"),
        Ticket("ticket-03-alt", month: 3, design: .year2026, rightEdge: .bleeds,
               imageSize: CGSize(width: 537, height: 350), bodyY: 51,
               top: 49, right: 37, fitTop: 33.1, fitRight: 25.0,
               sourceFile: "Ticket_March_2026.png", imagePath: "2/28"),
        Ticket("ticket-04-alt", month: 4, design: .year2026, rightEdge: .bleeds,
               imageSize: CGSize(width: 506, height: 375), bodyY: 76,
               top: 74, right: 6, fitTop: 49.9, fitRight: 4.0,
               sourceFile: "Ticket_April_2026.png", imagePath: "3/38"),
        Ticket("ticket-05-alt", month: 5, design: .year2026, rightEdge: .flush,
               imageSize: CGSize(width: 502, height: 364), bodyY: 65,
               top: 63, right: 0, fitTop: 42.5, fitRight: 0.0,
               sourceFile: "Ticket_May_2026.png", imagePath: "0/0c"),
        Ticket("ticket-06-alt", month: 6, design: .year2026, rightEdge: .flush,
               imageSize: CGSize(width: 501, height: 378), bodyY: 79,
               top: 77, right: 0, fitTop: 52.0, fitRight: 0.0,
               sourceFile: "Ticket_June_2026.png", imagePath: "e/e0"),
        Ticket("ticket-07-alt2", month: 7, design: .year2026, rightEdge: .flush,
               imageSize: CGSize(width: 501, height: 383), bodyY: 84,
               top: 82, right: 0, fitTop: 55.3, fitRight: 0.0,
               sourceFile: "Ticket_July_2026.png", imagePath: "c/c3"),
        Ticket("ticket-08-alt2", month: 8, design: .year2026, rightEdge: .bleeds,
               imageSize: CGSize(width: 504, height: 362), bodyY: 63,
               top: 61, right: 4, fitTop: 41.2, fitRight: 2.7,
               sourceFile: "Ticket_August_2026.png", imagePath: "b/b8"),
        Ticket("ticket-09-alt2", month: 9, design: .year2026, rightEdge: .bleeds,
               imageSize: CGSize(width: 516, height: 352), bodyY: 53,
               top: 51, right: 16, fitTop: 34.4, fitRight: 10.8,
               sourceFile: "Ticket_September_2026.png", imagePath: "f/fc"),
        Ticket("ticket-10-alt2", month: 10, design: .year2026, rightEdge: .flush,
               imageSize: CGSize(width: 501, height: 395), bodyY: 96,
               top: 94, right: 0, fitTop: 63.4, fitRight: 0.0,
               sourceFile: "Ticket_October_2026.png", imagePath: "e/e9"),
        Ticket("ticket-11-alt", month: 11, design: .year2025, rightEdge: .bleeds,
               imageSize: CGSize(width: 538, height: 382), bodyY: 83,
               top: 81, right: 38, fitTop: 54.7, fitRight: 25.6,
               sourceFile: "Ticket_November_2025.png", imagePath: "c/c9"),
        Ticket("ticket-12-alt", month: 12, design: .year2025, rightEdge: .bleeds,
               imageSize: CGSize(width: 508, height: 336), bodyY: 37,
               top: 35, right: 8, fitTop: 23.6, fitRight: 5.4,
               sourceFile: "Ticket_December_2025.png", imagePath: "0/0d"),
    ]

    public static func ticket(forMonth month: Int) -> Ticket? {
        guard (1...tickets.count).contains(month) else { return nil }
        return tickets[month - 1]
    }

    public static func ticket(at now: Date, clock: GameClock) -> Ticket {
        ticket(forMonth: clock.day(containing: now).month) ?? tickets[0]
    }
}
