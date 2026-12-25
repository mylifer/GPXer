import Observation
import SwiftUI
import TrackerCore

/// Kartın boyu ve hangi ekranda ne seçili. Uygulama kapanana dek ekranlar
/// kaldığı yerden sürsün diye seçimler burada durur.
@MainActor @Observable
final class Nav {
    static let shared = Nav()
    /// Kapalı kart: yalnızca gezinme çubuğu. Çubuk kartın içindedir, bu yüzden
    /// kart hangi boya çekilirse çekilsin yerinden kaybolmaz.
    static let peek = PresentationDetent.height(64)
    static let half = PresentationDetent.fraction(0.5)
    /// Yarım boyun hemen altındaki eşik: kart burada durmaz, küçülür (alttan
    /// geliyorsa açılır). Böylece
    /// sistemin istediği uzun çekme yerine kısa bir çekme yeter.
    static let edge = PresentationDetent.fraction(0.42)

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

    var detent = UserDefaults.standard.bool(forKey: "kapali") ? Nav.peek : UserDefaults.standard.bool(forKey: "buyuk") ? PresentationDetent.large : Nav.half
    /// Kartın boyu yalnızca gezinme çubuğuna yetiyor: içindeki ekran çizilmez.
    var low = UserDefaults.standard.bool(forKey: "kapali")
    /// Kart çekildi, yalnızca gezinme çubuğu duruyor.
    var folded: Bool { detent == Self.peek }
    /// Ayarlar açık mı.
    var settings = UserDefaults.standard.string(forKey: "ac") == "ayarlar"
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

    /// Kartı yarım boyda açar.
    func show() {
        asked = detent != Self.half
        detent = Self.half
    }

    /// Boyu parmak değil uygulama değiştirdi.
    @ObservationIgnored private var asked = false

    /// Kart aşağı çekildi: hangi boydan olursa olsun çubuğa dek küçülür.
    func resized(from old: PresentationDetent, to new: PresentationDetent) {
        defer { asked = false }
        if new == Self.edge { detent = old == Self.peek ? Self.half : Self.peek } else if old == .large, new == Self.half, !asked { detent = Self.peek }
    }
}
