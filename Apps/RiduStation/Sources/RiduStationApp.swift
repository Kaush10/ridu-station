import BackgroundTasks
import StationCore
import StationPublicUI
import StationPublicWidgets
import SwiftUI

@main
struct RiduStationApp: App {
    nonisolated private static let refreshIdentifier = "com.kaush.ridustation.refresh"
    @Environment(\.scenePhase) private var scenePhase
    @State private var station: PublicStation
    @State private var navigation = PublicNavigation()
    @State private var root: PublicRoot = .today
    #if DEBUG
    private let perfHUD = StationPerfHUD.enabled()
    #endif

    init() {
        #if DEBUG
        let defaults = UserDefaults.standard
        if let name = defaults.string(forKey: "PublicFixture"),
           let scene = PublicFixtureScene(rawValue: name) {
            let remoteArt = defaults.bool(forKey: "PublicFixtureRemoteArt")
            do {
                _station = State(initialValue: PublicStation(services: try PublicFixture.services(for: scene, remoteArt: remoteArt)))
            } catch {
                preconditionFailure("Could not load preview data: \(error)")
            }
            let link = defaults.string(forKey: "PublicRoute").flatMap(PublicLink.init(path:)) ?? scene.link
            _root = State(initialValue: link.root)
            let navigation = PublicNavigation()
            navigation.open(link)
            _navigation = State(initialValue: navigation)
            return
        }
        #endif
        _station = State(initialValue: PublicStation(services: .live()))
    }

    var body: some Scene {
        WindowGroup {
            StationShell(selection: $root, destinations: PublicRoot.allCases, onOpenAccount: { destination in
                navigation.present(.account, on: destination)
            })
            .background { PublicWidgetHost() }
            .environment(station)
            .environment(navigation)
            .preferredColorScheme(.dark)
            #if DEBUG
            .overlay(alignment: .topTrailing) { perfHUD }
            #endif
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await Task { await station.start() }.value
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task {
                        await station.resumed()
                        await station.refreshSystemPermissions()
                    }
                } else if phase == .background {
                    Task { await Self.scheduleBackgroundRefresh(at: station.nextBackgroundRefresh) }
                }
            }
            .onOpenURL { url in
                guard let link = PublicLink(url: url) else { return }
                root = link.root
                navigation.open(link)
            }
        }
        .backgroundTask(.appRefresh(Self.refreshIdentifier)) { await runBackgroundRefresh() }
    }

    private func runBackgroundRefresh() async {
        let previous = station.widgetSnapshot
        await station.backgroundRefresh()
        if station.widgetSnapshot != previous { PublicWidgetReloader.reload() }
        await Self.scheduleBackgroundRefresh(at: station.nextBackgroundRefresh)
    }

    @concurrent nonisolated private static func scheduleBackgroundRefresh(at earliest: Date?) async {
        let scheduler = BGTaskScheduler.shared
        guard let earliest else {
            scheduler.cancel(taskRequestWithIdentifier: Self.refreshIdentifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshIdentifier)
        request.earliestBeginDate = earliest
        do {
            try await scheduler.submitTaskRequest(request)
        } catch {
            StationDiagnostics.background.error("Could not schedule the next background refresh")
        }
    }
}
