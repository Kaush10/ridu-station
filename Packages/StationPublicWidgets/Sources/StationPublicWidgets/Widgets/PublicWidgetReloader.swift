import StationCore
import WidgetKit

public enum PublicWidgetReloader {
    public static func reload() {
        for kind in PublicWidgetKind.allCases {
            WidgetCenter.shared.reloadTimelines(ofKind: kind.rawValue)
        }
    }
}
