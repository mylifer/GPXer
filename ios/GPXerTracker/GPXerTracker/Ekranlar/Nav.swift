import Observation
import OSLog
import SwiftUI
import TrackerCore

/// Kartın boyu ve hangi ekranda ne seçili. Uygulama kapanana dek ekranlar
/// kaldığı yerden sürsün diye seçimler burada durur.
@MainActor @Observable
final class Nav {
    static let shared = Nav()
    /// Kapalı kart: yalnızca gezinme çubuğu. Çubuk kartın içindedir, bu yüzden
    /// kart hangi boya çekilirse çekilsin yerinden kaybolmaz.
    static let peek: PresentationDetent = if #available(iOS 26, *) { .height(98) } else { .height(60) }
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
    var settings = ["ayarlar", "cizgiler"].contains(UserDefaults.standard.string(forKey: "ac"))
    /// Benzetici denemesi: `-sekme 1` o sekmeyle açar.
    var tab = AppTab(rawValue: UserDefaults.standard.integer(forKey: "sekme")) ?? .today

    /// Açılan günün kayacağı satır (`denetim`); benzetici denemesi: `-in KİMLİK`.
    @ObservationIgnored var seek = UserDefaults.standard.string(forKey: "in")

    var today = Route.launch(.today)
    var history = Route.launch(.history)
    var places = Route.launch(.places)
    var passport = Route.launch(.passport)

    /// Bugün sekmesinde bakılan gün; nil: bugün.
    var day = UserDefaults.standard.string(forKey: "bak")
    /// Bugün sekmesinde birlikte bakılan günler (hafta, ay, seçilenler); nil: gün görünür.
    /// Benzetici denemesi: `-bakAy 2026-11`, `-bakHafta 2026-11-05`, `-bakGunler 2026-11-05,2026-11-09`.
    var group = Nav.launched()

    var query = UserDefaults.standard.string(forKey: "ara") ?? ""
    var source = Source.all
    /// 0: bütün yıllar.
    var year = 0
    var calendarDay = UserDefaults.standard.string(forKey: "takvimGun") ?? LogStore.dayName(Date())
    /// Takvim'de gün mü, hafta mı, ay mı, birkaç gün mü seçiliyor. Benzetici denemesi: `-takvimTur Hafta`.
    var pickMode = PickMode(rawValue: UserDefaults.standard.string(forKey: "takvimTur") ?? "") ?? .day
    var manyDays = Set((UserDefaults.standard.string(forKey: "takvimGunler") ?? "").split(separator: ",").map(String.init))
    /// Durduğum Yerler'in dönemi.
    enum Span: String, CaseIterable {
        case week = "Bu Hafta", month = "Bu Ay", year = "Bu Yıl", all = "Tüm Zamanlar"
        /// Dönemin başı; nil: sınır yok.
        var start: Double? {
            let c: Calendar.Component
            switch self {
            case .week: c = .weekOfYear
            case .month: c = .month
            case .year: c = .year
            case .all: return nil
            }
            return (Calendar.current.dateInterval(of: c, for: Date())?.start ?? Date()).timeIntervalSince1970
        }
    }
    var span = Span.month
    /// Benzetici denemesi: `-ac ucuslar` uçuşlarla açar.
    var travels = UserDefaults.standard.string(forKey: "ac") == "ucuslar" ? TravelsView.Kind.flights : .roads
    var unit = Unit(rawValue: UserDefaults.standard.string(forKey: "donem") ?? "") ?? .all
    /// 0: içinde bulunulan dönem, -1: önceki…
    var offset = 0

    private static let log = Logger(subsystem: "gpxer", category: "kart")
    private static func name(_ d: PresentationDetent) -> String { d == peek ? "çubuk" : d == edge ? "eşik" : d == half ? "yarım" : "tam" }

    private init() {}

    static func launched() -> DaySet? {
        let d = UserDefaults.standard
        if let m = d.string(forKey: "bakAy") { return .month(m) }
        if let w = d.string(forKey: "bakHafta") { return DaySet.week(of: w, DayCalendar.calendar) }
        return d.string(forKey: "bakGunler").flatMap { DaySet(picked: $0.split(separator: ",").map(String.init)) }
    }

    /// Bugün sekmesinde o günü gösterir.
    func look(at d: String) {
        group = nil
        day = d >= LogStore.dayName(Date()) ? nil : d
    }

    func backToToday() { group = nil; day = nil }

    /// Kartı yarım boyda açar.
    func show() {
        asked = detent != Self.half
        detent = Self.half
    }

    /// Haritada basılı tutulan yerin ekranını açık sekmede açar; üst üste
    /// basınca yığılmaz, yerini alır.
    func open(_ s: Spot) {
        func put(_ p: inout [Route]) {
            if case .spot = p.last { p.removeLast() }
            p.append(.spot(s))
        }
        switch tab {
        case .today: put(&today)
        case .history: put(&history)
        case .places: put(&places)
        case .passport: put(&passport)
        }
        show()
    }

    /// Haritadaki işarete dokununca açılan ekran, açık sekmenin üstüne gelir.
    func push(_ r: Route) {
        switch tab {
        case .today: today.append(r)
        case .history: history.append(r)
        case .places: places.append(r)
        case .passport: passport.append(r)
        }
        show()
    }

    /// Önde duran: hangi sekme, içinde hangi ekran.
    struct Front: Equatable { let tab: AppTab; let route: Route? }
    var front: Front {
        let path = switch tab { case .today: today; case .history: history; case .places: places; case .passport: passport }
        return Front(tab: tab, route: path.last)
    }

    /// Tam boydaki kartta haritası önemli bir ekran açılınca kart yarıya iner, harita
    /// görünür. Geri dönünce liste yine tam boydadır.
    func opened(from old: Front, to new: Front) {
        guard old.tab == new.tab else { lowered = false; return }
        if new.route?.onMap == true {
            guard detent == .large else { return }
            show()
            lowered = true
        } else if lowered {
            lowered = false
            guard detent == Self.half else { return }
            asked = true
            detent = .large
        }
    }

    /// Kartı `opened` yarıya indirdi.
    @ObservationIgnored private var lowered = false
    /// Boyu parmak değil uygulama değiştirdi.
    @ObservationIgnored private var asked = false

    /// Kart aşağı çekildi: hangi boydan olursa olsun çubuğa dek küçülür.
    func resized(from old: PresentationDetent, to new: PresentationDetent) {
        defer { asked = false }
        if !asked { lowered = false }
        let to: PresentationDetent? = new == Self.edge ? (old == Self.peek ? Self.half : Self.peek) : old == .large && new == Self.half && !asked ? Self.peek : nil
        Self.log.notice("kart boyu: \(Self.name(old)) → \(Self.name(new)), sonra \(to.map(Self.name) ?? "-")")
        if let to { detent = to }
    }
}
