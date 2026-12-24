import Foundation
import UserNotifications

/// Kayıt güvencesi. Uygulama öldüğünde haber veremeyeceği için uyarı önceden
/// kurulur ve yaşadıkça ertelenir: ertelenmezse kendiliğinden çalar.
enum Alerts {
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "uyari") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "uyari")
            if !newValue { center.removeAllPendingNotificationRequests() }
        }
    }
    static var districtsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "ilceUyari") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "ilceUyari") }
    }

    private static var center: UNUserNotificationCenter { .current() }
    @MainActor private static var lastAlive = 0.0

    static func ask() {
        // Benzetici denemesinde izin penceresi ekranı örtmesin.
        if UserDefaults.standard.bool(forKey: "autostart") { return }
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Beş dakikada bir: "45 dakika ses çıkmazsa uyar".
    @MainActor static func alive(force: Bool = false) {
        let now = Date().timeIntervalSince1970
        guard enabled, force || now - lastAlive > 300 else { return }
        lastAlive = now
        post("sustu", "Kayıt durmuş olabilir", "Uygulama 45 dakikadır çalışmıyor. Sürdürmek için dokunup açın.",
             UNTimeIntervalNotificationTrigger(timeInterval: 2700, repeats: false))
    }

    static func started() { center.removePendingNotificationRequests(withIdentifiers: ["kapali", "sabah"]) }

    static func stopped() {
        center.removePendingNotificationRequests(withIdentifiers: ["sustu"])
        guard enabled else { return }
        post("kapali", "Kayıt kapalı", "Üç saattir iz kaydedilmiyor.", UNTimeIntervalNotificationTrigger(timeInterval: 10_800, repeats: false))
        post("sabah", "Kayıt hâlâ kapalı", "Bugün kaydetmek için dokunup başlatın.",
             UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 9), repeats: true))
    }

    static func closed() {
        guard enabled else { return }
        post("kapandi", "GPXer Tracker kapatıldı", "İz kaydı durdu. Sürdürmek için dokunup açın.", nil)
    }

    static func permission() {
        guard enabled else { return }
        post("izin", "Konum izni değişti", "“Her Zaman” olmadan ekran kapalıyken kayıt yapılamaz.", nil)
    }

    static func storage() {
        guard enabled else { return }
        post("disk", "Kayıt diske yazılamıyor", "Telefonda yer kalmamış olabilir.", nil)
    }

    static func transfer(_ message: String) {
        guard enabled else { return }
        post("aktarma", "Günler aktarılamıyor", message, nil)
    }

    static func route(_ title: String, _ body: String) { post("rota", title, body, nil) }

    static func newDistrict(_ name: String) {
        guard districtsEnabled else { return }
        post("ilce-\(name)", "Yeni ilçe: \(name)", "Buraya ilk kez geldiniz.", nil)
    }

    private static func post(_ id: String, _ title: String, _ body: String, _ trigger: UNNotificationTrigger?) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        center.add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
    }
}
