import Foundation

extension HoYoLABPublicClient {
    public func polychromeLedger(for role: GameRole, month: PolychromeLedger.MonthID? = nil) async -> PolychromeLedger {
        let envelope: HoYoLABEnvelope
        do {
            envelope = try await transport.perform(.ledgerMonth, query: ledgerQuery(for: role, month: month))
        } catch {
            return .unavailable(.request(error))
        }
        guard envelope.retcode == 0 else {
            return .unavailable(HoYoLABError.retcodes[envelope.retcode].map { .request($0) }
                ?? .notOffered(retcode: envelope.retcode))
        }
        guard let wire = envelope.optionalPayload(WireLedger.self) else { return .unavailable(.noData) }
        guard let month = wire.month else { return .unavailable(.request(.decodeError)) }
        return .available(month)
    }

    func ledgerQuery(for role: GameRole, month: PolychromeLedger.MonthID? = nil) -> [URLQueryItem] {
        [
            URLQueryItem(name: "uid", value: role.uid.rawValue),
            URLQueryItem(name: "region", value: role.region.serverID),
            URLQueryItem(name: "month", value: month?.wireValue ?? ""),
        ]
    }
}

private struct WireLedger: Decodable {
    struct Currency: Decodable {
        let dataType: String
        let count: Int
    }

    struct Component: Decodable {
        let action: String
        let num: Int
        let percent: WirePercent
    }

    struct MonthData: Decodable {
        let list: [Currency]
        let incomeComponents: [Component]?
    }

    let dataMonth: String
    let monthData: MonthData
    let optionalMonth: [String]?

    var month: PolychromeLedger.Month? {
        guard let id = PolychromeLedger.MonthID(wireValue: dataMonth),
              let polychromes = count("PolychromesData") else { return nil }
        return PolychromeLedger.Month(
            month: id, polychromes: polychromes, masterTapes: count("MatserTapeData"), boopons: count("BooponsData"),
            sources: (monthData.incomeComponents ?? []).map {
                PolychromeLedger.Source(kind: PolychromeLedger.SourceKind(rawValue: $0.action), amount: $0.num,
                                        percent: $0.percent.value)
            },
            availableMonths: Set((optionalMonth ?? []).compactMap(PolychromeLedger.MonthID.init(wireValue:))).sorted())
    }

    private func count(_ type: String) -> Int? {
        monthData.list.first { $0.dataType == type }?.count
    }
}

private struct WirePercent: Decodable {
    let value: Double

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self), number.isFinite {
            value = number
        } else if let number = Double(try container.decode(String.self)), number.isFinite {
            value = number
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a percent")
        }
    }
}
