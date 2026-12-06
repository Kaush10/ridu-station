import Foundation
import OSLog

public enum StationDiagnostics {
    private static let subsystem = "com.kaush.ridustation"
    public static let network = Logger(subsystem: subsystem, category: "network")
    public static let store = Logger(subsystem: subsystem, category: "store")
    public static let auth = Logger(subsystem: subsystem, category: "auth")
    public static let background = Logger(subsystem: subsystem, category: "background")

    static func redactedRequest(_ request: URLRequest) -> String {
        switch request.httpMethod {
        case "GET": "GET"
        case "POST": "POST"
        default: "other method"
        }
    }
}
