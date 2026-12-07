import Foundation
import Testing
@testable import StationCore

struct StationDiagnosticStoreTests {
    @Test func exportKeepsTheNewestSixteenPayloadsAcrossLaunches() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = StationDiagnosticStore(directory: directory)
        try await store.record((1...19).map { .metrics(cpuSeconds: Double($0), scrollHitchTimeRatio: 0.125) })
        try await store.record([
            .diagnostics(crashCount: 1, hangCount: 3, longestHangSeconds: 2.5,
                         cpuExceptionCount: 1, longestCPUExceptionSeconds: 10),
        ])

        let reopened = StationDiagnosticStore(directory: directory)
        let json = try await reopened.export(.json)
        let report = try JSONDecoder().decode(Report.self, from: Data(json.utf8))
        #expect(report.schemaVersion == 1)
        #expect(report.payloads.count == 16)
        #expect(report.payloads.first == .metrics(cpuSeconds: 5, scrollHitchTimeRatio: 0.125))
        #expect(report.payloads.last == .diagnostics(crashCount: 1, hangCount: 3, longestHangSeconds: 2.5,
                                                      cpuExceptionCount: 1, longestCPUExceptionSeconds: 10))
        let lines = try await reopened.export(.text).split(separator: "\n")
        #expect(lines.first == "Ridu Station diagnostics (v1)")
        #expect(lines.last == "Diagnostics: crashes 1, hangs 3, longest hang seconds 2.5, CPU exceptions 1, longest CPU exception seconds 10.0")
    }

    @Test func exportOnlyIncludesFieldsInTheSummarySchema() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let contaminated = """
        {"schemaVersion":1,"payloads":[{"metrics":{"cpuSeconds":3,"cookie":"dummy-cookie","uid":"1000000042",
        "callStackTree":{},"authkey":"dummy-key","token":"dummy-token","headers":[]}}],"deviceIdentifier":"dummy-id"}
        """
        try Data(contaminated.utf8).write(to: directory.appending(path: "metric-kit-v1.json"))
        let store = StationDiagnosticStore(directory: directory)

        let json = try await store.export(.json)
        let fields = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let payloads = try #require(fields["payloads"] as? [[String: [String: Double]]])
        #expect(Set(fields.keys) == ["schemaVersion", "payloads"])
        #expect(payloads == [["metrics": ["cpuSeconds": 3]]])
        #expect(try await store.export(.text) == """
        Ridu Station diagnostics (v1)
        Metrics: CPU seconds 3.0, scroll hitch ratio unavailable
        """)
    }

    @Test func recordingRecoversFromAnUnreadableReport() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("truncated".utf8).write(to: directory.appending(path: "metric-kit-v1.json"))
        let store = StationDiagnosticStore(directory: directory)

        try await store.record([.metrics(cpuSeconds: nil, scrollHitchTimeRatio: 0.25)])

        #expect(try await store.export(.text) == """
        Ridu Station diagnostics (v1)
        Metrics: CPU seconds unavailable, scroll hitch ratio 0.25
        """)
    }

    private struct Report: Decodable {
        let schemaVersion: Int
        let payloads: [StationDiagnosticPayload]
    }
}
