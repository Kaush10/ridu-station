import StationDesignKit
import SwiftUI

struct SidebarSettingsSheet: View {
    var body: some View {
        StationDrawer(.fitted) {
            StationDrawerHeader("Settings", subtitle: "More settings are coming in a future update.")
        }
    }
}
