import Foundation
import Testing
@testable import StationCore

struct StationDiagnosticStoreTests {
    @Test func oversizedReportIsDiscardedBeforeAppending() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "metric-kit-v1.json")
        let metrics = String(repeating: #"{"metrics":{"cpuSeconds":7}},"#, count: 10_000)
        try Data(#"{"schemaVersion":1,"payloads":[\#(metrics.dropLast())]}"#.utf8).write(to: file)
        let store = StationDiagnosticStore(directory: directory)
        try await store.record([.metrics(cpuSeconds: 3, scrollHitchTimeRatio: nil)])
        let json = try await store.export(.json)
        let report = try JSONDecoder().decode(Report.self, from: Data(json.utf8))
        #expect(report.payloads == [.metrics(cpuSeconds: 3, scrollHitchTimeRatio: nil)])
    }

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

    @Test func exportNeverLeaksInjectedCookiesDSAuthorizationOrAuthkey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let contaminated = """
        {
            "schemaVersion": 1,
            "payloads": [{
                "metrics": {
                    "cpuSeconds": 4.5,
                    "ltoken_v2": "FAKE_DIAG_LTOKEN",
                    "ltmid_v2": "FAKE_DIAG_LTMID",
                    "cookie_token_v2": "FAKE_DIAG_COOKIE_TOKEN",
                    "account_mid_v2": "FAKE_DIAG_ACCOUNT_MID",
                    "Cookie": "ltoken_v2=FAKE_DIAG_LTOKEN; ltmid_v2=FAKE_DIAG_LTMID",
                    "Set-Cookie": "cookie_token_v2=FAKE_DIAG_SET_COOKIE; HttpOnly",
                    "DS": "1796395260,0a1b2c,b69ac2381695bc506210795a20d05bb0",
                    "Authorization": "Bearer FAKE_DIAG_BEARER",
                    "url": "https://example.test/api?authkey=FAKE_DIAG_AUTHKEY&lang=en"
                }
            }]
        }
        """
        try Data(contaminated.utf8).write(to: directory.appending(path: "metric-kit-v1.json"))
        let store = StationDiagnosticStore(directory: directory)

        let outputs = [try await store.export(.json), try await store.export(.text)]
        let forbidden = [
            "FAKE_DIAG_LTOKEN", "FAKE_DIAG_LTMID", "FAKE_DIAG_COOKIE_TOKEN", "FAKE_DIAG_ACCOUNT_MID",
            "FAKE_DIAG_SET_COOKIE", "b69ac2381695bc506210795a20d05bb0", "FAKE_DIAG_BEARER", "FAKE_DIAG_AUTHKEY",
            "ltoken_v2", "ltmid_v2", "cookie_token_v2", "account_mid_v2", "Set-Cookie", "Authorization", "authkey",
        ]
        for output in outputs {
            for secret in forbidden {
                #expect(!output.localizedCaseInsensitiveContains(secret), "Leaked \(secret) in diagnostic export: \(output)")
            }
        }
    }

    @Test func recordingSanitizesNonFiniteDoublesWithoutDroppingTheBatch() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = StationDiagnosticStore(directory: directory)

        try await store.record([
            .metrics(cpuSeconds: .nan, scrollHitchTimeRatio: 0.25),
            .metrics(cpuSeconds: 12.5, scrollHitchTimeRatio: .infinity),
            .diagnostics(crashCount: 2, hangCount: 1, longestHangSeconds: -.infinity,
                         cpuExceptionCount: 3, longestCPUExceptionSeconds: .nan),
            .diagnostics(crashCount: 0, hangCount: 1, longestHangSeconds: 1.5,
                         cpuExceptionCount: 0, longestCPUExceptionSeconds: nil),
        ])

        let json = try await store.export(.json)
        let report = try JSONDecoder().decode(Report.self, from: Data(json.utf8))
        #expect(report.payloads == [
            .metrics(cpuSeconds: nil, scrollHitchTimeRatio: 0.25),
            .metrics(cpuSeconds: 12.5, scrollHitchTimeRatio: nil),
            .diagnostics(crashCount: 2, hangCount: 1, longestHangSeconds: nil,
                         cpuExceptionCount: 3, longestCPUExceptionSeconds: nil),
            .diagnostics(crashCount: 0, hangCount: 1, longestHangSeconds: 1.5,
                         cpuExceptionCount: 0, longestCPUExceptionSeconds: nil),
        ])
        let text = try await store.export(.text)
        #expect(text.contains("Metrics: CPU seconds unavailable, scroll hitch ratio 0.25"))
        #expect(text.contains("Metrics: CPU seconds 12.5, scroll hitch ratio unavailable"))
        #expect(text.contains("Diagnostics: crashes 2, hangs 1, longest hang seconds unavailable, CPU exceptions 3, longest CPU exception seconds unavailable"))
    }

    @Test func exportRecoversCleanlyFromCorruptDiagnosticsFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{corrupt-json".utf8).write(to: directory.appending(path: "metric-kit-v1.json"))
        let store = StationDiagnosticStore(directory: directory)

        let json = try await store.export(.json)
        let report = try JSONDecoder().decode(Report.self, from: Data(json.utf8))
        #expect(report.schemaVersion == 1)
        #expect(report.payloads.isEmpty)
        #expect(try await store.export(.text) == "Ridu Station diagnostics (v1)")
    }

    private struct Report: Decodable {
        let schemaVersion: Int
        let payloads: [StationDiagnosticPayload]
    }
}
