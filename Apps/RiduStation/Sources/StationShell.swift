import StationDesignKit
import StationPublicUI
import SwiftUI

struct StationShell: View {
    @Environment(PublicNavigation.self) private var navigation
    @Environment(PublicStation.self) private var station
    @Binding var root: PublicRoot
    @State private var showsSidebar = false
    @State private var opensAccount = false

    var body: some View {
        NavigationStack {
            PublicRootView(root: root)
                .navigationTitle(root.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Menu", systemImage: "sidebar.left") { showsSidebar = true }
                    }
                }
        }
        .sheet(isPresented: $showsSidebar, onDismiss: openAccountIfRequested) {
            NavigationStack {
                List {
                    ForEach(PublicRoot.allCases) { destination in
                        Button {
                            root = destination
                            showsSidebar = false
                        } label: {
                            HStack {
                                Label(destination.title, systemImage: destination.symbol)
                                Spacer()
                                if let fact = destination.sidebarFact(station.inputs) {
                                    Text(fact.value)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    Button("Account", systemImage: "person.crop.circle") {
                        opensAccount = true
                        showsSidebar = false
                    }
                }
                .navigationTitle("Ridu Station")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { showsSidebar = false }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if let battery = station.inputs.today?.battery.estimated(at: station.inputs.now) {
                        ProgressView(value: Double(battery.current), total: Double(battery.max)) {
                            Text("\(battery.current) / \(battery.max)")
                        }
                        .padding()
                    }
                }
            }
        }
    }

    private func openAccountIfRequested() {
        guard opensAccount else { return }
        opensAccount = false
        navigation.present(.account, on: root)
    }
}
