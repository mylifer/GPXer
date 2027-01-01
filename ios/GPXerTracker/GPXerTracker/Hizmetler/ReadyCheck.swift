import CoreLocation
import CoreMotion
import UIKit

/// Yola Çıkış Kontrolü'nün bir satırı: telefon kaydı eksiksiz yapabilecek durumda mı.
struct ReadyCheck: Identifiable {
    /// Düzeltildiği yer.
    enum Fix { case settings, recording }

    let title: String
    let value: String
    /// Ne yapılmalı; nil: uygun.
    var advice: String?
    var fix: Fix?
    var id: String { title }

    /// Yalnızca sorulunca bakılır; arkada çalışan bir şey yoktur.
    @MainActor static func all() -> [ReadyCheck] {
        let m = CLLocationManager(), device = UIDevice.current, rec = Recorder.shared.recording
        var out = [ReadyCheck(title: "Konum Kaydı", value: rec ? "Açık" : "Kapalı", advice: rec ? nil : "Kayıt kapalıyken hiçbir yer kaydedilmez.", fix: .recording)]
        switch m.authorizationStatus {
        case .authorizedAlways: out.append(.init(title: "Konum İzni", value: "Her Zaman"))
        case .authorizedWhenInUse: out.append(.init(title: "Konum İzni", value: "Kullanırken", advice: "“Her Zaman” seçin; yoksa ekran kapalıyken kayıt kesilebilir.", fix: .settings))
        default: out.append(.init(title: "Konum İzni", value: "Kapalı", advice: "Konum iznini açın.", fix: .settings))
        }
        let exact = m.accuracyAuthorization == .fullAccuracy
        out.append(.init(title: "Kesin Konum", value: exact ? "Açık" : "Kapalı", advice: exact ? nil : "Kapalıyken konum kilometrelerce kayar.", fix: .settings))
        let moves = CMMotionActivityManager.authorizationStatus() == .authorized
        out.append(.init(title: "Hareket ve Fitness", value: moves ? "Açık" : "Kapalı", advice: moves ? nil : "Kapalıyken pil daha çok harcanır, ulaşım türü yanlış bulunabilir.", fix: .settings))
        let wakes = UIApplication.shared.backgroundRefreshStatus == .available
        out.append(.init(title: "Arka Planda Yenileme", value: wakes ? "Açık" : "Kapalı", advice: wakes ? nil : "Kapalıyken sistem uygulamayı yeniden başlatamaz.", fix: .settings))
        let low = ProcessInfo.processInfo.isLowPowerModeEnabled
        out.append(.init(title: "Düşük Güç Modu", value: low ? "Açık" : "Kapalı", advice: low ? "Uzun yolda kapatın; iOS arkadaki uygulamaları kısıyor." : nil))
        // Recorder ölçümü zaten açar; benzeticide pil bilinmez (-1).
        if device.batteryLevel >= 0 {
            let full = device.batteryState == .charging || device.batteryState == .full, weak = device.batteryLevel < 0.2 && !full
            out.append(.init(title: "Pil", value: Double(device.batteryLevel).formatted(.percent.precision(.fractionLength(0)).locale(Locale(identifier: "tr"))) + (full ? ", şarjda" : ""), advice: weak ? "Yola çıkmadan şarj edin." : nil))
        }
        if let b = try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage {
            out.append(.init(title: "Boş Yer", value: b.formatted(.byteCount(style: .file)), advice: b < 500_000_000 ? "Yer açın; dolu telefonda kayıt yazılamaz." : nil))
        }
        return out
    }
}
