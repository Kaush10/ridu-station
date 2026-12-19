import Foundation

public enum StationDiagnosticPayload: Codable, Equatable, Sendable {
    case metrics(cpuSeconds: Double?, scrollHitchTimeRatio: Double?)
    case diagnostics(crashCount: Int, hangCount: Int, longestHangSeconds: Double?,
                     cpuExceptionCount: Int, longestCPUExceptionSeconds: Double?)

    fileprivate var text: String {
        switch self {
        case let .metrics(cpu, hitch):
            "Metrics: CPU seconds \(Self.display(cpu)), scroll hitch ratio \(Self.display(hitch))"
        case let .diagnostics(crashes, hangs, hang, exceptions, cpu):
            "Diagnostics: crashes \(crashes), hangs \(hangs), longest hang seconds \(Self.display(hang)), "
                + "CPU exceptions \(exceptions), longest CPU exception seconds \(Self.display(cpu))"
        }
    }

    fileprivate var sanitized: StationDiagnosticPayload {
        switch self {
        case let .metrics(cpu, hitch):
            .metrics(cpuSeconds: Self.finite(cpu), scrollHitchTimeRatio: Self.finite(hitch))
        case let .diagnostics(crashes, hangs, hang, exceptions, cpu):
            .diagnostics(
                crashCount: crashes,
                hangCount: hangs,
                longestHangSeconds: Self.finite(hang),
                cpuExceptionCount: exceptions,
                longestCPUExceptionSeconds: Self.finite(cpu)
            )
        }
    }

    private static func finite(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return value
    }

    private static func display(_ value: Double?) -> String {
        finite(value).map { String($0) } ?? "unavailable"
    }
}

public actor StationDiagnosticStore {
    public enum Format: Sendable { case json, text }

    public static let local = StationDiagnosticStore(
        directory: .cachesDirectory.appending(path: "RiduStationDiagnostics", directoryHint: .isDirectory)
    )
    private static let capacity = 16
    private let directory: URL
    private var file: URL { directory.appending(path: "metric-kit-v1.json") }

    init(directory: URL) {
        self.directory = directory
    }

    public func record(_ payloads: [StationDiagnosticPayload]) throws {
        guard !payloads.isEmpty else { return }
        let previous = try readRecoveringFromDecodeFailure().payloads
        let records = Array((previous + payloads.suffix(Self.capacity)).suffix(Self.capacity)).map(\.sanitized)
        let data = try StoreFiles.encoder().encode(Report(payloads: records))
        try StoreFiles.createFolder(directory)
        try StoreFiles.write(data, to: file)
    }

    public func export(_ format: Format) throws -> String {
        let report = try readRecoveringFromDecodeFailure()
        switch format {
        case .json:
            let encoded = String(decoding: try StoreFiles.encoder().encode(report), as: UTF8.self)
            return StationRedactor.redact(encoded)
        case .text:
            let rendered = (["Ridu Station diagnostics (v\(report.schemaVersion))"] + report.payloads.map(\.text))
                .joined(separator: "\n")
            return StationRedactor.redact(rendered)
        }
    }

    private func readRecoveringFromDecodeFailure() throws -> Report {
        do {
            return try read()
        } catch is DecodingError {
            StationLog.record(.store(.diagnosticsDecodeFailed))
            return Report(payloads: [])
        }
    }

    private func read() throws -> Report {
        guard let data = try StoreFiles.read(file) else { return Report(payloads: []) }
        let report = try StoreFiles.decoder().decode(Report.self, from: data)
        return Report(payloads: Array(report.payloads.suffix(Self.capacity)).map(\.sanitized))
    }

    private struct Report: Codable {
        var schemaVersion: Int = 1
        let payloads: [StationDiagnosticPayload]
    }
}
