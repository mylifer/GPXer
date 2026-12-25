import ActivityKit
import Foundation
import OSLog
import TrackerCore

/// Canlı Etkinlik: yolculuk kilit ekranında ve Dynamic Island'da görünür.
/// iOS onu yalnızca uygulama öndeyken (ya da Kısayollar'la) başlatmaya izin
/// verir; güncellemesi arka planda da olur. Kayıt sürdükçe kalır, sekiz saat
/// sonra sistem bitirir. O yokken Island'da yalnızca iOS'un konum işareti
/// görünür; o işaret basılı tutunca büyümez.
@MainActor
enum LiveTrip {
    static let key = "canliEtkinlik"
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: key) == nil || UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// Son başlatma denemesinin hatası; Ayarlar'da yazar.
    private(set) static var failure: String?

    /// Ayarlar'daki açıklama: telefonda neden görünmediği ekrandan anlaşılsın.
    static var status: String {
        if !ActivityAuthorizationInfo().areActivitiesEnabled { return "Kapalı: iPhone'un Ayarlar'ında bu uygulama için Canlı Etkinlikler'e izin verin." }
        if let a = newest { return "Çalışıyor, \(a.attributes.started.formatted(date: .omitted, time: .shortened)) saatinde başladı." }
        return failure.map { "Başlatılamadı: \($0)" } ?? "Çalışmıyor: kayıt açıkken uygulamayı yeniden açın."
    }

    private static var running: [Activity<TripActivity>] {
        Activity<TripActivity>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
    }
    /// Yenilenirken eskisi bir an daha yaşar: güncelleme ona gitmesin.
    private static var newest: Activity<TripActivity>? { running.max { $0.attributes.started < $1.attributes.started } }
    static var isOn: Bool { !running.isEmpty }

    /// Son gösterilen durum ve günü. Konum içermez.
    private struct Last: Codable { var day: String; var state: TripActivity.ContentState }
    private static func save(_ s: TripActivity.ContentState) {
        guard let d = try? JSONEncoder().encode(Last(day: LogStore.dayName(.now), state: s)) else { return }
        UserDefaults.standard.set(d, forKey: "canliSon")
    }

    /// Bugün en son gösterilen durum.
    static var last: TripActivity.ContentState? {
        guard let d = UserDefaults.standard.data(forKey: "canliSon"), let l = try? JSONDecoder().decode(Last.self, from: d), l.day == LogStore.dayName(.now) else { return nil }
        return l.state
    }

    private static func content(_ s: TripActivity.ContentState) -> ActivityContent<TripActivity.ContentState> {
        // Yolda uygulama susarsa ekran eski bilgiyi doğruymuş gibi göstermesin.
        // Dururken susması olağandır: bilgi yalnızca gün dönünce eskir.
        let cal = Calendar.current, today = cal.startOfDay(for: .now), midnight = cal.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        return ActivityContent(state: s, staleDate: s.moving ? Date().addingTimeInterval(1200) : midnight)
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

    /// Yenisi gerekiyor mu? Sekiz saatlik süre uygulama açıldığında baştan
    /// başlasın; eski sürümün başlattığı da eski görünümüyle kalmasın.
    private static var fresh: Bool {
        guard UserDefaults.standard.string(forKey: "canliSurum") == build, let a = newest else { return false }
        return Date().timeIntervalSince(a.attributes.started) < 3600
    }
    private static var build: String? { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String }

    /// Uygulama açılır açılmaz, günün hesabı beklenmeden. iOS başlatmaya yalnızca
    /// uygulama öndeyken izin verir: hemen çıkan kullanıcıda hesap geç kalırdı.
    static func open(_ s: TripActivity.ContentState) { if !fresh { request(s) } }

    static func start(_ s: TripActivity.ContentState) { if fresh { update(s) } else { save(s); request(s) } }

    private static func request(_ real: TripActivity.ContentState) {
        guard enabled, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let old = running
        do {
            _ = try Activity.request(attributes: TripActivity(started: Date()), content: content(shown(real)))
            UserDefaults.standard.set(build, forKey: "canliSurum")
            failure = nil
            // Eskisi ancak yenisi başlayınca kalkar: başlatılamazsa Island boş kalmasın.
            Task { for a in old { await a.end(nil, dismissalPolicy: .immediate) } }
        } catch {
            failure = error.localizedDescription
            Logger(subsystem: "gpxer", category: "canli").error("başlamadı: \(error)")
            if let a = newest { let c = content(shown(real)); Task { await a.update(c) } }
        }
    }

    static func update(_ s: TripActivity.ContentState) {
        guard let a = newest else { return }
        if !enabled { return end() }
        save(s)
        let c = content(shown(s))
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
