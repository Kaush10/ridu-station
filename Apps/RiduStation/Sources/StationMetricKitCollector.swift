import Foundation
import MetricKit
import StationCore

nonisolated final class StationMetricKitCollector: NSObject, MXMetricManagerSubscriber {
    @MainActor static let shared = StationMetricKitCollector()

    private override init() {
        super.init()
        MXMetricManager.shared.add(self)
    }

    func didReceive(_ payloads: [MXMetricPayload]) {
        persist(payloads.compactMap { payload in
            let cpu = payload.cpuMetrics?.cumulativeCPUTime.converted(to: .seconds).value
            let hitch = payload.animationMetrics?.scrollHitchTimeRatio.value
            let cpuSeconds = cpu.flatMap(Self.finiteMeasurement)
            let scrollHitchTimeRatio = hitch.flatMap(Self.finiteMeasurement)
            guard cpuSeconds != nil || scrollHitchTimeRatio != nil else { return nil }
            return .metrics(cpuSeconds: cpuSeconds, scrollHitchTimeRatio: scrollHitchTimeRatio)
        })
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        persist(payloads.compactMap { payload in
            let crashes = payload.crashDiagnostics?.count ?? 0
            let hangs = payload.hangDiagnostics ?? []
            let cpuExceptions = payload.cpuExceptionDiagnostics ?? []
            guard crashes > 0 || !hangs.isEmpty || !cpuExceptions.isEmpty else { return nil }
            return .diagnostics(
                crashCount: crashes,
                hangCount: hangs.count,
                longestHangSeconds: hangs.compactMap {
                    Self.finiteMeasurement($0.hangDuration.converted(to: .seconds).value)
                }.max(),
                cpuExceptionCount: cpuExceptions.count,
                longestCPUExceptionSeconds: cpuExceptions.compactMap {
                    Self.finiteMeasurement($0.totalCPUTime.converted(to: .seconds).value)
                }.max()
            )
        })
    }

    private static func finiteMeasurement(_ value: Double) -> Double? {
        value.isFinite && value >= 0 ? value : nil
    }

    private func persist(_ payloads: [StationDiagnosticPayload]) {
        Task {
            do {
                try await StationDiagnosticStore.local.record(payloads)
            } catch {
                StationLog.record(.store(.diagnosticsWriteFailed))
            }
        }
    }
}
