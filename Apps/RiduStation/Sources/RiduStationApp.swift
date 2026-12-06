import StationPublicUI
import StationPublicWidgets
import SwiftUI

@main
struct RiduStationApp: App {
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
            .task { await Task { await station.start() }.value }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task {
                        await station.resumed()
                        await station.refreshSystemPermissions()
                    }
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
