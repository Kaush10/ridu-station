import Foundation

public actor EnkaZZZClient {
    static let userAgent = "StationPublic/1.0"
    private static let endpoint = URL(string: "https://enka.network/api/zzz/uid/")!

    private let session: URLSession
    private let calculator: StatCalculator
    private let now: @Sendable () -> Date
    private var cache: [GameUID: EnkaShowcase] = [:]

    public init(session: URLSession, tables: EnkaTables, now: @escaping @Sendable () -> Date = { Date() }) {
        self.session = session
        calculator = StatCalculator(tables: tables)
        self.now = now
    }

    public func showcase(uid: GameUID) async throws(EnkaError) -> EnkaShowcase {
        if let cached = cache[uid], now() < cached.refreshesAt { return cached }
        do throws(EnkaError) {
            let data = try await fetch(uid)
            let showcase = try EnkaShowcase(response: data, uid: uid, calculator: calculator, fetchedAt: now())
            cache[uid] = showcase
            return showcase
        } catch {
            if !Task.isCancelled, error != .network(.cancelled) {
                StationLog.record(.network(.enkaRequestFailed))
            }
            throw error
        }
    }

    private func fetch(_ uid: GameUID) async throws(EnkaError) -> Data {
        var request = URLRequest(url: Self.endpoint.appending(path: uid.rawValue))
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await session.httpData(for: request)
        } catch let error as URLError {
            throw error.meansOffline ? .offline : .network(error.code)
        } catch {
            throw .network(.unknown)
        }
        switch response.statusCode {
        case 200: return data
        case 400: throw .invalidUID
        case 404: throw .playerNotFound
        case 424: throw .unavailable
        case 429: throw .rateLimited
        case 500...599: throw .serverError(status: response.statusCode)
        default: throw .unexpectedStatus(response.statusCode)
        }
    }
}
