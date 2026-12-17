#if DEBUG
import SwiftUI

struct OverhangAndPerfLab: View {
    private let staticPlate: Bool
    private let autoScroll: Bool
    private let onClose: (() -> Void)?

    init(staticPlate: Bool = false, autoScroll: Bool = false, onClose: (() -> Void)? = nil) {
        self.staticPlate = staticPlate
        self.autoScroll = autoScroll
        self.onClose = onClose
    }

    init(arguments: [String]) {
        let index = arguments.firstIndex(of: "-perfPlate")
        let plate = index.flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        self.init(staticPlate: plate == "static", autoScroll: arguments.contains("-perfAutoScroll"))
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            PerfGlassLab(staticPlate: staticPlate, autoScroll: autoScroll)
            if let onClose {
                Button("Close", action: onClose)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }
        }
        .preferredColorScheme(.dark)
    }
}

public extension View {
    /// Covers the app with the PERF lab when launched with `-overhangLab`, optionally `-perfPlate glass|static`
    /// and `-perfAutoScroll`.
    func overhangLabLaunch(arguments: [String]) -> some View {
        overlay {
            if arguments.contains("-overhangLab") {
                OverhangAndPerfLab(arguments: arguments)
            }
        }
    }
}
#endif
