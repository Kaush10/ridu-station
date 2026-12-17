import Foundation
import MetricKit
import StationCore

nonisolated final class StationMetricKitCollector: NSObject, MXMetricManagerSubscriber {
    static let maxBatchPayloads = 16
    static let maxStoredSummaries = 16
    static let maxSummaryFileBytes = 32 * 1024
    static let maxRedactedStringLength = 160

    struct TelemetrySummary: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Equatable, Sendable {
            case metrics
            case diagnostics
        }

        let kind: Kind
        let appVersion: String?
        let crashCount: Int
        let hangCount: Int
        let longestHangSeconds: Double?
        let oomCount: Int
        let cpuExceptionCount: Int
        let longestCPUExceptionSeconds: Double?
        let peakMemoryMB: Double?
        let cpuSeconds: Double?
        let scrollHitchTimeRatio: Double?
        let terminationReason: String?

        func sanitized() -> TelemetrySummary {
            TelemetrySummary(
                kind: kind,
                appVersion: appVersion.flatMap(StationMetricKitCollector.sanitizedVersion),
                crashCount: max(0, crashCount),
                hangCount: max(0, hangCount),
                longestHangSeconds: longestHangSeconds.flatMap(StationMetricKitCollector.finiteMeasurement),
                oomCount: max(0, oomCount),
                cpuExceptionCount: max(0, cpuExceptionCount),
                longestCPUExceptionSeconds: longestCPUExceptionSeconds.flatMap(StationMetricKitCollector.finiteMeasurement),
                peakMemoryMB: peakMemoryMB.flatMap(StationMetricKitCollector.finiteMeasurement),
                cpuSeconds: cpuSeconds.flatMap(StationMetricKitCollector.finiteMeasurement),
                scrollHitchTimeRatio: scrollHitchTimeRatio.flatMap(StationMetricKitCollector.finiteMeasurement),
                terminationReason: terminationReason.flatMap {
                    let clean = StationMetricKitCollector.redact($0)
                    return clean.isEmpty ? nil : clean
                }
            )
        }
    }

    @MainActor static let shared = StationMetricKitCollector()

    private let diagnosticStore: StationDiagnosticStore
    private let summaryStore: TelemetrySummaryStore
    private let subscribed: Bool

    private override init() {
        self.diagnosticStore = .local
        self.summaryStore = TelemetrySummaryStore(
            file: URL.cachesDirectory
                .appending(path: "RiduStationDiagnostics", directoryHint: .isDirectory)
                .appending(path: "telemetry-summary-v1.json")
        )
        self.subscribed = true
        super.init()
        MXMetricManager.shared.add(self)
    }

    init(diagnosticStore: StationDiagnosticStore, summaryFile: URL, subscribe: Bool = false) {
        self.diagnosticStore = diagnosticStore
        self.summaryStore = TelemetrySummaryStore(file: summaryFile)
        self.subscribed = subscribe
        super.init()
        if subscribe {
            MXMetricManager.shared.add(self)
        }
    }

    deinit {
        if subscribed {
            MXMetricManager.shared.remove(self)
        }
    }

    func didReceive(_ payloads: [MXMetricPayload]) {
        let bounded = payloads.suffix(Self.maxBatchPayloads)
        var corePayloads: [StationDiagnosticPayload] = []
        var summaries: [TelemetrySummary] = []

        for payload in bounded {
            let cpuSeconds = (payload.cpuMetrics?.cumulativeCPUTime
                .converted(to: .seconds).value).flatMap(Self.finiteMeasurement)
            let scrollHitchTimeRatio = (payload.animationMetrics?.scrollHitchTimeRatio
                .value).flatMap(Self.finiteMeasurement)
            let peakMemoryMB = (payload.memoryMetrics?.peakMemoryUsage
                .converted(to: .megabytes).value).flatMap(Self.finiteMeasurement)

            let fg = payload.applicationExitMetrics?.foregroundExitData
            let bg = payload.applicationExitMetrics?.backgroundExitData
            let oomCount = max(0, fg?.cumulativeMemoryResourceLimitExitCount ?? 0)
                + max(0, bg?.cumulativeMemoryResourceLimitExitCount ?? 0)
                + max(0, bg?.cumulativeMemoryPressureExitCount ?? 0)
            let watchdogCount = max(0, fg?.cumulativeAppWatchdogExitCount ?? 0)
                + max(0, bg?.cumulativeAppWatchdogExitCount ?? 0)
            let crashExitCount = max(0, fg?.cumulativeAbnormalExitCount ?? 0)
                + max(0, fg?.cumulativeBadAccessExitCount ?? 0)
                + max(0, fg?.cumulativeIllegalInstructionExitCount ?? 0)
                + max(0, bg?.cumulativeAbnormalExitCount ?? 0)
                + max(0, bg?.cumulativeBadAccessExitCount ?? 0)
                + max(0, bg?.cumulativeIllegalInstructionExitCount ?? 0)
            let cpuLimitCount = max(0, bg?.cumulativeCPUResourceLimitExitCount ?? 0)

            if cpuSeconds != nil || scrollHitchTimeRatio != nil {
                corePayloads.append(.metrics(cpuSeconds: cpuSeconds, scrollHitchTimeRatio: scrollHitchTimeRatio))
            }
            if oomCount > 0 || watchdogCount > 0 || crashExitCount > 0 || cpuLimitCount > 0 {
                corePayloads.append(.diagnostics(
                    crashCount: crashExitCount + oomCount,
                    hangCount: watchdogCount,
                    longestHangSeconds: nil,
                    cpuExceptionCount: cpuLimitCount,
                    longestCPUExceptionSeconds: nil
                ))
            }

            let hasSignal = cpuSeconds != nil || scrollHitchTimeRatio != nil || peakMemoryMB != nil
                || oomCount > 0 || watchdogCount > 0 || crashExitCount > 0 || cpuLimitCount > 0
            if hasSignal {
                summaries.append(TelemetrySummary(
                    kind: .metrics,
                    appVersion: Self.sanitizedVersion(payload.latestApplicationVersion),
                    crashCount: crashExitCount,
                    hangCount: watchdogCount,
                    longestHangSeconds: nil,
                    oomCount: oomCount,
                    cpuExceptionCount: cpuLimitCount,
                    longestCPUExceptionSeconds: nil,
                    peakMemoryMB: peakMemoryMB,
                    cpuSeconds: cpuSeconds,
                    scrollHitchTimeRatio: scrollHitchTimeRatio,
                    terminationReason: nil
                ))
            }
        }

        persist(payloads: corePayloads, summaries: summaries)
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let bounded = payloads.suffix(Self.maxBatchPayloads)
        var corePayloads: [StationDiagnosticPayload] = []
        var summaries: [TelemetrySummary] = []

        for payload in bounded {
            let crashes = payload.crashDiagnostics ?? []
            let hangs = payload.hangDiagnostics ?? []
            let cpuExceptions = payload.cpuExceptionDiagnostics ?? []
            guard !crashes.isEmpty || !hangs.isEmpty || !cpuExceptions.isEmpty else { continue }

            let longestHang = hangs.compactMap {
                Self.finiteMeasurement($0.hangDuration.converted(to: .seconds).value)
            }.max()
            let longestCPU = cpuExceptions.compactMap {
                Self.finiteMeasurement($0.totalCPUTime.converted(to: .seconds).value)
            }.max()
            let version = crashes.first?.applicationVersion
                ?? hangs.first?.applicationVersion
                ?? cpuExceptions.first?.applicationVersion
            let reason = crashes.compactMap(\.terminationReason).first
                .map { Self.redact($0) }
                .flatMap { $0.isEmpty ? nil : $0 }

            corePayloads.append(.diagnostics(
                crashCount: crashes.count,
                hangCount: hangs.count,
                longestHangSeconds: longestHang,
                cpuExceptionCount: cpuExceptions.count,
                longestCPUExceptionSeconds: longestCPU
            ))
            summaries.append(TelemetrySummary(
                kind: .diagnostics,
                appVersion: version.flatMap(Self.sanitizedVersion),
                crashCount: crashes.count,
                hangCount: hangs.count,
                longestHangSeconds: longestHang,
                oomCount: 0,
                cpuExceptionCount: cpuExceptions.count,
                longestCPUExceptionSeconds: longestCPU,
                peakMemoryMB: nil,
                cpuSeconds: nil,
                scrollHitchTimeRatio: nil,
                terminationReason: reason
            ))
        }

        persist(payloads: corePayloads, summaries: summaries)
    }

    func record(summaries: [TelemetrySummary], payloads: [StationDiagnosticPayload] = []) async {
        await Self.record(
            summaries: summaries,
            payloads: payloads,
            diagnosticStore: diagnosticStore,
            summaryStore: summaryStore
        )
    }

    private static func record(
        summaries: [TelemetrySummary],
        payloads: [StationDiagnosticPayload],
        diagnosticStore: StationDiagnosticStore,
        summaryStore: TelemetrySummaryStore
    ) async {
        let boundedPayloads = Array(payloads.suffix(Self.maxBatchPayloads))
        let boundedSummaries = summaries.suffix(Self.maxBatchPayloads).map { $0.sanitized() }
        if !boundedPayloads.isEmpty {
            do {
                try await diagnosticStore.record(boundedPayloads)
            } catch {
                StationLog.record(.store(.diagnosticsWriteFailed))
            }
        }
        if !boundedSummaries.isEmpty {
            do {
                try await summaryStore.record(boundedSummaries)
            } catch {
                StationLog.record(.store(.diagnosticsWriteFailed))
            }
        }
    }

    func loadSummaries() async -> [TelemetrySummary] {
        await summaryStore.load()
    }

    static func redact(_ text: String, maxLength: Int = maxRedactedStringLength) -> String {
        var result = text
        for rule in Redactor.rules {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = rule.regex.stringByReplacingMatches(in: result, options: [], range: range,
                                                         withTemplate: rule.replacement)
        }
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.count > maxLength else { return result }
        return String(result.prefix(maxLength))
    }

    static func sanitizedVersion(_ version: String) -> String? {
        let allowed = CharacterSet(charactersIn: "0123456789.-+abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let filtered = String(version.unicodeScalars.filter { allowed.contains($0) }.prefix(32))
        return filtered.isEmpty ? nil : filtered
    }

    static func finiteMeasurement(_ value: Double) -> Double? {
        value.isFinite && value >= 0 ? value : nil
    }

    private func persist(payloads: [StationDiagnosticPayload], summaries: [TelemetrySummary]) {
        guard !payloads.isEmpty || !summaries.isEmpty else { return }
        let diagnosticStore = self.diagnosticStore
        let summaryStore = self.summaryStore
        Task {
            await Self.record(
                summaries: summaries,
                payloads: payloads,
                diagnosticStore: diagnosticStore,
                summaryStore: summaryStore
            )
        }
    }
}

private nonisolated enum Redactor {
    struct Rule: Sendable {
        let regex: NSRegularExpression
        let replacement: String
    }

    static let rules: [Rule] = [
        compile(#"(?i)(?:cookie|ltoken(?:_v2)?|ltuid(?:_v2)?|cookie_token(?:_v2)?|account_mid_v2|authkey|authorization|token|secret|password|session)\s*[:=]\s*[^\s;,&"']+"#,
                "<redacted-secret>"),
        compile(#"(?i)\bbearer\s+[A-Za-z0-9._~+/=-]+"#, "Bearer <redacted-secret>"),
        compile(#"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, "<redacted-email>"),
        compile(#"https?://[^\s"'<>]+"#, "<redacted-url>"),
        compile(#"(?:/private)?(?:/Users/|/var/mobile/Containers/Data/Application/|/var/containers/Bundle/Application/)[^\s"'<>:;,)\]]+"#,
                "<redacted-path>"),
        compile(#"\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b"#,
                "<redacted-id>"),
        compile(#"\b(?:\d{1,3}\.){3}\d{1,3}\b"#, "<redacted-ip>"),
        compile(#"\b\d{8,}\b"#, "<redacted-id>"),
        compile(#"[\r\n\t]+"#, " "),
        compile(#" {2,}"#, " "),
    ]

    private static func compile(_ pattern: String, _ replacement: String) -> Rule {
        // Every pattern above is a compile-time constant validated by unit tests.
        let regex = try! NSRegularExpression(pattern: pattern)
        return Rule(regex: regex, replacement: replacement)
    }
}

private actor TelemetrySummaryStore {
    private struct Report: Codable {
        var schemaVersion: Int = 1
        var summaries: [StationMetricKitCollector.TelemetrySummary]
    }

    private let file: URL

    init(file: URL) {
        self.file = file
    }

    func load() -> [StationMetricKitCollector.TelemetrySummary] {
        guard let data = try? Data(contentsOf: file),
              let report = try? JSONDecoder().decode(Report.self, from: data) else {
            return []
        }
        return Array(report.summaries.suffix(StationMetricKitCollector.maxStoredSummaries))
    }

    func record(_ additions: [StationMetricKitCollector.TelemetrySummary]) throws {
        guard !additions.isEmpty else { return }
        var combined = Array((load() + additions.suffix(StationMetricKitCollector.maxStoredSummaries))
            .suffix(StationMetricKitCollector.maxStoredSummaries))

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var data = try encoder.encode(Report(summaries: combined))
        while data.count > StationMetricKitCollector.maxSummaryFileBytes, combined.count > 1 {
            combined.removeFirst()
            data = try encoder.encode(Report(summaries: combined))
        }
        guard data.count <= StationMetricKitCollector.maxSummaryFileBytes else { return }

        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        Self.excludeFromBackup(directory)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        Self.excludeFromBackup(file)
    }

    private static func excludeFromBackup(_ url: URL) {
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
    }
}
