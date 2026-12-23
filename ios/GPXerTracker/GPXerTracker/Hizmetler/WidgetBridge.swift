import Foundation
import TrackerCore
import WidgetKit

enum WidgetBridge {
    static let group = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String

    static func write(_ s: WidgetState) {
        guard let group, let d = try? JSONEncoder().encode(s) else { return }
        UserDefaults(suiteName: group)?.set(d, forKey: "durum")
        WidgetCenter.shared.reloadAllTimelines()
    }
}
