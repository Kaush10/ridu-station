#if DEBUG
import Foundation
import StationCore
import StationDesignKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct PerfGlassLab: View {
    struct Section: Identifiable {
        let id: String
        let agents: [CatalogAgent]
    }

    private static let hudStyle = PublicTextStyle(11, .medium, tabular: true, maxScale: 1)
    private static let sectionStyle = PublicTextStyle(11, .semibold, tracking: 0.12, color: PublicColor.faint)

    @State private var staticPlate: Bool
    @State private var position = ScrollPosition(edge: .top)
    @State private var travel: CGFloat = 0
    @State private var result: PerfProbeResult?
    @State private var running = false
    private let autoScroll: Bool
    private let sections: [Section]

    init(staticPlate: Bool, autoScroll: Bool) {
        _staticPlate = State(initialValue: staticPlate)
        self.autoScroll = autoScroll
        let agents = PublicCatalog.bundled.agents
        var order: [String] = []
        var groups: [String: [CatalogAgent]] = [:]
        for agent in agents {
            if groups[agent.attribute.rawValue] == nil { order.append(agent.attribute.rawValue) }
            groups[agent.attribute.rawValue, default: []].append(agent)
        }
        sections = order.map { Section(id: $0, agents: groups[$0] ?? []) }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Picker("Plate", selection: $staticPlate) {
                    Text("Glass plate").tag(false)
                    Text("Static plate").tag(true)
                }
                .pickerStyle(.segmented)
                Button(running ? "Probing" : "Run probe") { running = true }
                    .disabled(running)
            }
            .padding(.horizontal, PublicMetric.gutter)
            Text(result?.summary ?? "\(sections.reduce(0) { $0 + $1.agents.count }) agents · probe not run")
                .publicText(Self.hudStyle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, PublicMetric.gutter)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(sections) { section in
                        Text("\(section.id.uppercased()) · \(section.agents.count)").publicText(Self.sectionStyle)
                        GlassEffectContainer {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 20) {
                                ForEach(section.agents, id: \.id) { agent in
                                    PerfGlassTile(agent: agent, staticPlate: staticPlate)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, PublicMetric.gutter)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { max(0, $0.contentSize.height - $0.containerSize.height) } action: {
                travel = $1
            }
            .background {
                if running {
                    PerfProbe(travel: travel, staticPlate: staticPlate, scroll: { position.scrollTo(y: $0) }) { finished in
                        result = finished
                        running = false
                        position.scrollTo(edge: .top)
                    }
                }
            }
        }
        .padding(.top, 48)
        .background(PublicColor.ground)
        .task {
            guard autoScroll else { return }
            try? await Task.sleep(for: .seconds(2))
            running = true
        }
    }
}

private struct PerfGlassTile: View {
    static let size = CGSize(width: 118, height: 178)
    static let name = PublicTextStyle(15, .semibold, color: PublicColor.text, maxScale: 1)
    static let meta = PublicTextStyle(12, tabular: true, color: PublicColor.figureDim, maxScale: 1)
    static let grade = PublicTextStyle(13, .heavy, expanded: true, color: PublicColor.text, maxScale: 1)

    let agent: CatalogAgent
    let staticPlate: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            art
            plate
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .overlay(alignment: .topLeading) {
            OfficialIcon(agent.attribute, sub: agent.subAttribute, size: 16)
                .frame(width: 26, height: 26)
                .glassEffect(.regular, in: .circle)
                .padding(6)
        }
        .overlay(alignment: .topLeading) {
            Capsule()
                .fill(agent.rarity == .s ? PublicColor.rankS : PublicColor.rankA)
                .frame(width: Self.size.width - 28, height: 2)
                .offset(x: 14, y: 122)
        }
        .frame(maxWidth: .infinity)
    }

    private var art: some View {
        Group {
            if let framing = AgentArtFraming(agent.artFace, role: .tile) {
                PublicFramedImage(agent.portrait, framing: framing.cacheName) {
                    framing.place(image: $0, frame: $1)
                } placeholder: {
                    Color.clear
                }
            } else {
                Color.clear
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(PublicColor.recess)
        .clipShape(.rect(cornerRadius: PublicRadius.tile))
        .crtGlass(radius: PublicRadius.tile, depth: .tile)
    }

    @ViewBuilder
    private var plate: some View {
        let content = VStack(alignment: .leading, spacing: 1) {
            Text(agent.name).publicText(Self.name).lineLimit(1).truncationMode(.tail)
                .frame(height: 20)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("60 · M0").publicText(Self.meta).lineLimit(1)
                Spacer(minLength: 0)
                Text("SSS").publicText(Self.grade).lineLimit(1)
            }
            .frame(height: 16)
        }
        .padding(EdgeInsets(top: 6, leading: 10, bottom: 7, trailing: 10))
        .frame(maxWidth: .infinity, alignment: .leading)
        if staticPlate {
            content
                .background(PublicColor.black.opacity(0.55), in: .rect(cornerRadius: PublicRadius.instrument))
                .padding(4)
        } else {
            content
                .glassEffect(.regular.tint(PublicColor.black.opacity(0.32)), in: .rect(cornerRadius: PublicRadius.instrument))
                .padding(4)
        }
    }
}

struct PerfProbeResult: Encodable {
    let frames: Int
    let meanMs: Double
    let p95Ms: Double
    let maxMs: Double
    let over8ms: Int
    let over16ms: Int
    let displayHz: Int
    let staticPlate: Bool
    let path: String

    init(intervals: [Double], displayHz: Int, staticPlate: Bool) {
        let sorted = intervals.sorted()
        frames = intervals.count
        meanMs = intervals.isEmpty ? 0 : intervals.reduce(0, +) / Double(intervals.count) * 1000
        p95Ms = sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int((Double(sorted.count) * 0.95).rounded(.up)) - 1)] * 1000
        maxMs = (sorted.last ?? 0) * 1000
        over8ms = intervals.count { $0 > 0.00833 }
        over16ms = intervals.count { $0 > 0.0167 }
        self.displayHz = displayHz
        self.staticPlate = staticPlate
        path = FileManager.default.temporaryDirectory.appending(path: "perf-lab.json").path()
    }

    var summary: String {
        String(format: "%d frames · mean %.2f · p95 %.2f · max %.2f ms · >8.33 %d · >16.7 %d · %d Hz · %@", frames, meanMs,
               p95Ms, maxMs, over8ms, over16ms, displayHz, staticPlate ? "static" : "glass")
    }

    func write() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: URL(filePath: path), options: .atomic)
    }
}

#if os(iOS)
private struct PerfProbe: UIViewRepresentable {
    static let speed: CGFloat = 1800

    let travel: CGFloat
    let staticPlate: Bool
    let scroll: (CGFloat) -> Void
    let finish: (PerfProbeResult) -> Void

    func makeCoordinator() -> Driver { Driver() }

    func makeUIView(context: Context) -> UIView {
        context.coordinator.start(travel: travel, staticPlate: staticPlate, scroll: scroll, finish: finish)
        return UIView()
    }

    func updateUIView(_ view: UIView, context: Context) {}

    static func dismantleUIView(_ view: UIView, coordinator: Driver) {
        coordinator.stop()
    }

    final class Driver: NSObject {
        private var link: CADisplayLink?
        private var travel: CGFloat = 0
        private var offset: CGFloat = 0
        private var down = true
        private var previous: CFTimeInterval?
        private var intervals: [Double] = []
        private var hz = 0
        private var staticPlate = false
        private var scroll: (CGFloat) -> Void = { _ in }
        private var finish: (PerfProbeResult) -> Void = { _ in }

        func start(travel: CGFloat, staticPlate: Bool, scroll: @escaping (CGFloat) -> Void,
                   finish: @escaping (PerfProbeResult) -> Void) {
            self.travel = travel
            self.staticPlate = staticPlate
            self.scroll = scroll
            self.finish = finish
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
            let interval = link.targetTimestamp - link.timestamp
            if interval > 0 { hz = max(hz, Int((1 / interval).rounded())) }
            defer { previous = link.timestamp }
            guard let previous else { return }
            let delta = link.timestamp - previous
            intervals.append(delta)
            offset += (down ? 1 : -1) * PerfProbe.speed * delta
            if down, offset >= travel {
                offset = travel
                down = false
            } else if !down, offset <= 0 {
                offset = 0
                stop()
                let result = PerfProbeResult(intervals: intervals, displayHz: hz, staticPlate: staticPlate)
                result.write()
                finish(result)
                return
            }
            scroll(offset)
        }
    }
}
#else
private struct PerfProbe: View {
    let travel: CGFloat
    let staticPlate: Bool
    let scroll: (CGFloat) -> Void
    let finish: (PerfProbeResult) -> Void

    var body: some View {
        Color.clear.onAppear { finish(PerfProbeResult(intervals: [], displayHz: 0, staticPlate: staticPlate)) }
    }
}
#endif
#endif
