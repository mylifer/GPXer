// Yalnızca iPhone: saat ve Linux derlemesinde ActivityKit yoktur.
#if os(iOS)
import ActivityKit
import Foundation

/// Kilit ekranında ve Dynamic Island'da görünen yolculuk. Konum içermez.
public struct TripActivity: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var moving: Bool
        /// "Araçta", "Duruyor"…
        public var status: String
        /// SF Symbols adı.
        public var icon: String
        /// Yolculuğun ya da duruşun başı.
        public var since: Date
        /// Bu yolculuk.
        public var meters: Double
        public var today: Double

        public init(moving: Bool, status: String, icon: String, since: Date, meters: Double, today: Double) {
            self.moving = moving; self.status = status; self.icon = icon; self.since = since; self.meters = meters; self.today = today
        }
    }

    public var started: Date
    public init(started: Date) { self.started = started }
}
#endif
