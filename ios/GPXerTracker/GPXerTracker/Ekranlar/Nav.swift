import Observation
import SwiftUI
import TrackerCore

/// Hangi ekranda ne seçili. Kart kapanınca içindeki ekranlar yok olur; yeniden
/// açılınca kaldığı yerden sürsün diye seçimler burada durur.
@MainActor @Observable
final class Nav {
    static let shared = Nav()
    static let half = PresentationDetent.fraction(0.5)

    enum Source: String, CaseIterable { case all = "Tümü", phone = "iPhone", desktop = "Bilgisayar" }

    enum Unit: String, CaseIterable {
        case week = "Hafta", month = "Ay", year = "Yıl", all = "Tümü"
        var component: Calendar.Component? {
            switch self {
            case .all: nil
            case .year: .year
            case .month: .month
            case .week: .weekOfYear
            }
        }
    }

    /// Kart açık mı; kapalıyken yalnızca harita görünür.
    var open = !UserDefaults.standard.bool(forKey: "kapali")
    var detent = UserDefaults.standard.bool(forKey: "buyuk") ? PresentationDetent.large : Nav.half
    /// Benzetici denemesi: `-sekme 1` o sekmeyle açar.
    var tab = AppTab(rawValue: UserDefaults.standard.integer(forKey: "sekme")) ?? .today

    var today = Route.launch(.today)
    var history = Route.launch(.history)
    var places = Route.launch(.places)
    var passport = Route.launch(.passport)

    var query = UserDefaults.standard.string(forKey: "ara") ?? ""
    var source = Source.all
    /// 0: bütün yıllar.
    var year = 0
    var calendarDay = UserDefaults.standard.string(forKey: "takvimGun") ?? LogStore.dayName(Date())
    var placesThisMonth = true
    var unit = Unit(rawValue: UserDefaults.standard.string(forKey: "donem") ?? "") ?? .all
    /// 0: içinde bulunulan dönem, -1: önceki…
    var offset = 0

    private init() {}

    func show() { detent = Self.half; open = true }
}
