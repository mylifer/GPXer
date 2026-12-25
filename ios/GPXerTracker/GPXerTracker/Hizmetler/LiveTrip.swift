import ActivityKit
import Foundation
import OSLog
import TrackerCore

/// Canlı Etkinlik: yolculuk kilit ekranında ve Dynamic Island'da görünür.
/// iOS onu yalnızca uygulama öndeyken (ya da Kısayollar'la) başlatmaya izin
/// verir; güncellemesi arka planda da olur. Sekiz saat sonra sistem bitirir.
@MainActor
enum LiveTrip {
    static let key = "canliEtkinlik"
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// Bu kadar süre durulunca kendiliğinden kalkar.
    private static let idle = 3600.0

    private static var running: [Activity<TripActivity>] {
        Activity<TripActivity>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
    }
    static var isOn: Bool { !running.isEmpty }

    private static func content(_ s: TripActivity.ContentState) -> ActivityContent<TripActivity.ContentState> {
        // Uygulama susarsa ekran eski bilgiyi doğruymuş gibi göstermesin.
        ActivityContent(state: s, staleDate: Date().addingTimeInterval(1200))
    }

    /// Benzetici denemesi (`-canliOrnek YES`): uydurma bir gün.
    private static func shown(_ s: TripActivity.ContentState) -> TripActivity.ContentState {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "canliOrnek") {
            let bars: [DayChart.Bar] = [
                .init(hour: 7, mode: .foot, meters: 600), .init(hour: 8, mode: .foot, meters: 400), .init(hour: 8, mode: .vehicle, meters: 2800),
                .init(hour: 9, mode: .vehicle, meters: 5400), .init(hour: 10, mode: .vehicle, meters: 2100), .init(hour: 12, mode: .foot, meters: 900),
                .init(hour: 13, mode: .foot, meters: 1300), .init(hour: 14, mode: .vehicle, meters: 11_100),
            ]
            let line = [0, 0, 0, 0, 0, 0, 200, 400, 600, 1000, 1000, 2400, 3800, 5000, 6400, 7800, 9200, 10_300, 11_300, 11_300, 11_300, 11_300, 11_300, 11_300, 11_300, 11_500, 11_900, 12_100, 12_200, 12_600, 13_100, 13_500, 13_500, 16_200, 24_600]
            let usual = [0, 0, 0, 0, 0, 0, 0, 600, 3500, 7000, 9000, 10_600, 12_000, 13_800, 16_000, 18_200, 20_500, 22_800, 25_000, 26_600, 28_000, 29_000, 29_500, 29_800, 30_000]
            return .init(moving: true, status: "Araçta", icon: TravelMode.vehicle.icon, since: Date().addingTimeInterval(-1090), meters: 8400, today: 24_600, chart: DayChart(first: 6, now: 14.5, bars: bars, line: line, usual: usual))
        }
        #endif
        return s
    }

    static func start(_ real: TripActivity.ContentState) {
        let s = shown(real)
        guard enabled, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // Sekiz saatlik süre uygulama her açıldığında baştan başlasın. Eski sürümün
        // başlattığı etkinlik eski görünümüyle kalmasın diye güncellemede yenilenir.
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String, same = UserDefaults.standard.string(forKey: "canliSurum") == build
        if same, let a = running.first, Date().timeIntervalSince(a.attributes.started) < 3600 { return update(s) }
        end()
        do {
            _ = try Activity.request(attributes: TripActivity(started: Date()), content: content(s))
            UserDefaults.standard.set(build, forKey: "canliSurum")
        } catch { Logger(subsystem: "gpxer", category: "canli").error("başlamadı: \(error)") }
    }

    static func update(_ real: TripActivity.ContentState) {
        let s = shown(real)
        guard let a = running.first else { return }
        if !enabled || (!s.moving && Date().timeIntervalSince(max(s.since, a.attributes.started)) > idle) { return end() }
        let c = content(s)
        Task { await a.update(c) }
    }

    static func end() {
        let all = running
        Task { for a in all { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    /// Uygulama kapatılırken: donmuş bilgi ekranda kalmasın.
    static func endNow() {
        let all = running, done = DispatchSemaphore(value: 0)
        guard !all.isEmpty else { return }
        Task.detached {
            for a in all { await a.end(nil, dismissalPolicy: .immediate) }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 2)
    }
}
