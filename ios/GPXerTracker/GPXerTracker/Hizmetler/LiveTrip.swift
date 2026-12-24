import ActivityKit
import Foundation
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

    static func start(_ s: TripActivity.ContentState) {
        guard enabled, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // Sekiz saatlik süre uygulama her açıldığında baştan başlasın.
        if let a = running.first, Date().timeIntervalSince(a.attributes.started) < 3600 { return update(s) }
        end()
        _ = try? Activity.request(attributes: TripActivity(started: Date()), content: content(s))
    }

    static func update(_ s: TripActivity.ContentState) {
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
