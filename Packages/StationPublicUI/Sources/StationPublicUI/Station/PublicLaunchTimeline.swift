#if DEBUG || TESTFLIGHT
import Foundation
import Synchronization

/// `-visorPerfLog`: when each cold-launch milestone landed, in seconds since the process started. Rewritten to
/// Documents/launch-timeline.csv at every mark, so a device run can be copied off at any point.
nonisolated enum PublicLaunchTimeline {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-visorPerfLog")
    private static let lines = Mutex(["mark,s_since_process_start"])

    static func mark(_ name: String) {
        guard enabled else { return }
        let line = name + "," + String(format: "%.4f", sinceProcessStart())
        guard let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        // Written under the lock, so a later mark never loses to an earlier one's slower write.
        lines.withLock { lines in
            lines.append(line)
            try? Data(lines.joined(separator: "\n").utf8).write(to: folder.appending(path: "launch-timeline.csv"))
        }
    }

    private static func sinceProcessStart() -> Double {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&query, 4, &info, &size, nil, 0) == 0 else { return -1 }
        let start = info.kp_proc.p_un.__p_starttime
        return Date().timeIntervalSince1970 - (Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
    }
}
#endif
