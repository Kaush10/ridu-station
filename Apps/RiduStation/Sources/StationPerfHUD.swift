#if DEBUG && os(iOS)
import StationCore
import StationDesignKit
import SwiftUI
import UIKit

struct StationPerfHUD: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var readout = "— fps · — ms/s · — ms · — MB\nSurface cache · — hit · — miss · — oversized"

    private init() {}

    static func enabled(defaults: UserDefaults = .standard) -> Self? {
        guard defaults.bool(forKey: "StationPerfHUD") else { return nil }
        return Self()
    }

    var body: some View {
        Text(readout)
            .fixedPublicFont(.lcd(10, .medium))
            .foregroundStyle(PublicColor.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(PublicColor.black.opacity(0.85), in: Capsule())
            .padding(8)
            .background {
                if scenePhase == .active {
                    DisplayLinkReader { readout = $0 }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct DisplayLinkReader: UIViewRepresentable {
    let report: (String) -> Void

    func makeCoordinator() -> Monitor { Monitor(report: report) }

    func makeUIView(context: Context) -> UIView {
        context.coordinator.start()
        return UIView()
    }

    func updateUIView(_ view: UIView, context: Context) {}

    static func dismantleUIView(_ view: UIView, coordinator: Monitor) {
        coordinator.stop()
    }

    final class Monitor: NSObject {
        private let report: (String) -> Void
        private var link: CADisplayLink?
        private var lastTimestamp: CFTimeInterval?
        private var expectedInterval: CFTimeInterval = 0
        private var lastReport: CFTimeInterval?
        private var tracker = FrameBudgetTracker(window: .milliseconds(500))

        init(report: @escaping (String) -> Void) {
            self.report = report
        }

        func start() {
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        func stop() {
            link?.invalidate()
            link = nil
        }

        @objc private func tick(_ link: CADisplayLink) {
            let previous = lastTimestamp
            let expected = expectedInterval
            lastTimestamp = link.timestamp
            expectedInterval = link.targetTimestamp - link.timestamp
            guard let previous, expected > 0 else { return }
            tracker.record(frameDuration: .seconds(link.timestamp - previous), targetFrameDuration: .seconds(expected))
            if lastReport == nil { lastReport = previous }
            guard let lastReport, link.timestamp - lastReport >= 0.5 else { return }
            self.lastReport = link.timestamp

            let metrics = tracker.metrics
            let memory = Self.footprintMB().map { String(format: "%.0f MB", $0) } ?? "— MB"
            let surface = StationDesignKit.StationPerf.surfaceCacheCounts
            report(String(format: "%.0f fps · %.1f hitch ms/s · %.1f max ms · %@",
                          metrics.framesPerSecond, metrics.hitchMillisecondsPerSecond, metrics.maxFrameMilliseconds, memory)
                   + "\nSurface cache · \(surface.hits) hit · \(surface.misses) miss · \(surface.oversizedFallbacks) oversized")
        }

        private static func footprintMB() -> Double? {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
            let capacity = Int(count)
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
                }
            }
            guard result == KERN_SUCCESS else { return nil }
            return Double(info.phys_footprint) / 1_000_000
        }
    }
}
#endif
