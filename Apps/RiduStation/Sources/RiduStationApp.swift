import StationPublicUI
import StationPublicWidgets
import SwiftUI

@main
struct RiduStationApp: App {
    private static let backgroundRefresh = BackgroundRefreshCoordinator(
        scheduler: SystemBackgroundRefreshScheduler(),
        station: launchStation,
        refresh: {
            let previous = launchStation.widgetSnapshot
            await launchStation.backgroundRefresh()
            guard !Task.isCancelled else { return }
            if launchStation.widgetSnapshot != previous { PublicWidgetReloader.reload() }
            if let snapshot = launchStation.widgetSnapshot {
                await PublicLiveActivityDriver().refreshRunning(snapshot, at: launchStation.now(),
                                                               isOn: launchStation.inputs.notify.liveActivity)
            }
        }
    )

    @Environment(\.scenePhase) private var scenePhase
    private let station: PublicStation
    @State private var navigation = PublicNavigation()
    @State private var root: PublicRoot = .today
    @State private var stage = PublicStage()
    #if DEBUG
    private static let visorHatchLab = ProcessInfo.processInfo.arguments.contains("-visorHatchLab")
    private static let artLab = ProcessInfo.processInfo.arguments.contains("-artLab")
    private static let overhangLab = ProcessInfo.processInfo.arguments.contains("-overhangLab")
    private static let fixtureScene = StationStateFixture.current?.scene ?? UserDefaults.standard.string(forKey: "PublicFixture")
        .flatMap(PublicFixtureScene.init(rawValue:)) ?? (visorHatchLab || artLab || overhangLab ? .today : nil)
    private let perfHUD = StationPerfHUD.enabled()
    #endif

    private static let launchStation: PublicStation = {
        #if DEBUG
        if let scene = fixtureScene {
            let remoteArt = UserDefaults.standard.bool(forKey: "PublicFixtureRemoteArt")
            let defaults = UserDefaults.standard
            do {
                return PublicStation(services: try PublicFixture.services(
                    for: scene, remoteArt: remoteArt,
                    checkInLatency: defaults.double(forKey: "PublicFixtureCheckInLatency"),
                    latency: defaults.double(forKey: "PublicFixtureLatency"),
                    offline: defaults.bool(forKey: "PublicFixtureOffline"),
                    warmCache: defaults.bool(forKey: "PublicFixtureWarmCache")))
            } catch {
                preconditionFailure("Could not load preview data: \(error)")
            }
        }
        #endif
        return PublicStation(services: .live())
    }()

    init() {
        _ = StationMetricKitCollector.shared
        station = Self.launchStation
        Self.backgroundRefresh.register()
        #if RIDU_PAID_PASS
        #if DEBUG && RIDU_LOCAL_ICONS
        StationIconStore.enableLocalIconPreview()
        #endif
        StationIconStore.start()
        #endif
        #if DEBUG
        if let scene = Self.fixtureScene {
            let link = StationStateFixture.current?.link
                ?? UserDefaults.standard.string(forKey: "PublicRoute").flatMap(PublicLink.init(path:)) ?? scene.link
            _root = State(initialValue: link.root)
            let navigation = PublicNavigation()
            navigation.open(link)
            StationStateFixture.current?.prepare(navigation)
            _navigation = State(initialValue: navigation)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            StationEntrance(root: root) {
                StationShell(selection: $root, destinations: PublicRoot.allCases, onOpenSettings: {
                    navigation.presentSettings(on: root)
                }, onOpenAccount: { destination in
                    navigation.present(.account, on: destination)
                })
                .overlay { PublicStageHost(stage: stage) }
            }
            .background { PublicWidgetHost() }
            .onChange(of: station.welcomeState) { previous, current in
                guard previous == .admitted, current == .welcome else { return }
                root = .today
                navigation = PublicNavigation()
                stage = PublicStage()
            }
            #if DEBUG || TESTFLIGHT
            .visorColdLaunch(arguments: ProcessInfo.processInfo.arguments, environment: ProcessInfo.processInfo.environment)
            .visorHatchLabLaunch(arguments: ProcessInfo.processInfo.arguments)
            #endif
            #if DEBUG
            .officialArtLabLaunch(arguments: ProcessInfo.processInfo.arguments)
            .overhangLabLaunch(arguments: ProcessInfo.processInfo.arguments)
            .deckLabLaunch()
            .onDeckLabLaunch()
            #endif
            .environment(station)
            .environment(navigation)
            .environment(\.publicStage, stage)
            .preferredColorScheme(.dark)
            #if DEBUG
            .overlay(alignment: .topTrailing) { perfHUD }
            #endif
            #if RIDU_PAID_PASS
            .task(id: scenePhase) {
                if scenePhase == .active { await StationIconStore.becameActive() }
            }
            #endif
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await Task { await station.start() }.value
            }
            .task(id: scenePhase) {
                if scenePhase == .active { await station.runForegroundClock() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await station.resumed() }
                } else if phase == .background {
                    Task { await Self.backgroundRefresh.scheduleNextRefresh() }
                }
            }
            .onOpenURL { url in
                guard let link = PublicLink(url: url) else { return }
                root = link.root
                navigation.open(link)
            }
        }
    }
}
