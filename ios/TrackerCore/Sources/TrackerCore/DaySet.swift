import Foundation

/// Haritada birlikte bakılan günler: bir hafta, bir ay ya da tek tek seçilenler.
public enum DaySet: Hashable, Sendable {
    /// Haftanın ilk günü.
    case week(String)
    /// "2026-12"
    case month(String)
    /// Sıralı, her gün bir kez.
    case days([String])

    /// Aradaki günler de eklenince en çok bu kadar gün seçilir.
    public static let limit = 366

    /// Tek tek seçilen günler; hiç gün yoksa nil.
    public init?(picked: some Sequence<String>) {
        let list = Set(picked).sorted()
        guard !list.isEmpty else { return nil }
        self = .days(list)
    }

    /// Günün haftası; haftanın ilk günü takvimden gelir.
    public static func week(of day: String, _ cal: Calendar) -> DaySet? {
        DayIndex.date(day, cal).flatMap { cal.dateInterval(of: .weekOfYear, for: $0) }.map { .week(DayIndex.name($0.start, cal)) }
    }

    public static func month(of day: String) -> DaySet { .month(String(day.prefix(7))) }

    /// İlk gün ve son günden sonraki gün (hariç).
    public func range(_ cal: Calendar) -> (from: String, to: String)? {
        func after(_ day: String, _ c: Calendar.Component, _ n: Int) -> (from: String, to: String)? {
            DayIndex.date(day, cal).flatMap { cal.date(byAdding: c, value: n, to: $0) }.map { (day, DayIndex.name($0, cal)) }
        }
        switch self {
        case .week(let d): return after(d, .day, 7)
        case .month(let m): return after(m + "-01", .month, 1)
        case .days(let l):
            guard let a = l.first, let b = l.last, let end = after(b, .day, 1) else { return nil }
            return (a, end.to)
        }
    }

    /// Seçimdeki bütün günler, kaydı olmayanlar da.
    public func names(_ cal: Calendar) -> [String] {
        if case .days(let l) = self { return l }
        return range(cal).map { Self.between($0.from, $0.to, cal) } ?? []
    }

    /// Önceki ya da sonraki hafta, ay. Tek tek seçilen günlerin sonrakisi yoktur.
    public func moved(_ n: Int, _ cal: Calendar) -> DaySet? {
        switch self {
        case .week(let d): DayIndex.date(d, cal).flatMap { cal.date(byAdding: .day, value: 7 * n, to: $0) }.map { .week(DayIndex.name($0, cal)) }
        case .month(let m): DayIndex.date(m + "-01", cal).flatMap { cal.date(byAdding: .month, value: n, to: $0) }.map { .month(of: DayIndex.name($0, cal)) }
        case .days: nil
        }
    }

    /// Seçilenlerin arası da dolunca; eklenecek gün yoksa ya da aralık çok uzunsa nil.
    public static func filled(_ picked: Set<String>, _ cal: Calendar) -> Set<String>? {
        guard let r = DaySet(picked: picked)?.range(cal) else { return nil }
        let all = between(r.from, r.to, cal)
        return all.count > picked.count && all.count <= limit ? Set(all) : nil
    }

    /// `to` hariç.
    private static func between(_ from: String, _ to: String, _ cal: Calendar) -> [String] {
        guard var d = DayIndex.date(from, cal) else { return [] }
        var out: [String] = []
        while out.count <= limit {
            let name = DayIndex.name(d, cal)
            guard name < to, let next = cal.date(byAdding: .day, value: 1, to: d) else { break }
            out.append(name)
            d = next
        }
        return out
    }
}

extension DaySet {
    /// Seçimin ekrandaki adı.
    public struct Words: Equatable, Sendable {
        /// Büyük başlık ve altındaki satır: "Geçen Hafta", "21 – 27 Aralık".
        public var title: String
        public var detail: String
        /// Tek satırda tam adı: "21 – 27 Aralık 2026".
        public var full: String
    }

    public func words(_ cal: Calendar, locale: Locale = .current, today: Date = Date()) -> Words {
        let style = Date.FormatStyle(locale: locale, calendar: cal, timeZone: cal.timeZone)
        guard let r = range(cal), let a = DayIndex.date(r.from, cal), let end = DayIndex.date(r.to, cal), let b = cal.date(byAdding: .day, value: -1, to: end) else { return Words(title: "", detail: "", full: "") }
        let year = b.formatted(style.year()), together = cal.isDate(a, equalTo: b, toGranularity: .month)
        // "21 – 27 Aralık", "28 Ara – 3 Oca"
        let span = together ? a.formatted(style.day()) + " – " + b.formatted(style.day().month(.wide)) : a.formatted(style.day().month(.abbreviated)) + " – " + b.formatted(style.day().month(.abbreviated))
        switch self {
        case .month: return Words(title: a.formatted(style.month(.wide)), detail: year, full: a.formatted(style.month(.wide).year()))
        case .week:
            let now = cal.dateInterval(of: .weekOfYear, for: today)?.start, before = now.flatMap { cal.date(byAdding: .day, value: -7, to: $0) }
            let name = a == now ? "Bu Hafta" : a == before ? "Geçen Hafta" : nil
            return Words(title: name ?? span, detail: name == nil ? year : span, full: span + " " + year)
        case .days(let l):
            if l.count == 1 {
                let one = a.formatted(style.day().month(.wide))
                return Words(title: one, detail: year, full: one + " " + year)
            }
            if cal.dateComponents([.day], from: a, to: end).day == l.count { return Words(title: span, detail: "\(l.count) gün · " + year, full: span + " " + year) }
            let list = together && l.count <= 8 ? l.map { String(Int($0.suffix(2)) ?? 0) }.joined(separator: ", ") + " " + b.formatted(style.month(.wide)) + " " + year : span + " " + year + " arasında"
            return Words(title: "\(l.count) Gün", detail: list, full: list)
        }
    }
}

extension Passport {
    /// Seçilen günlerin okunacak kaydı.
    public struct Pick: Equatable, Sendable {
        public var id: String
        /// Boşsa kaydın bütün günleri seçimdedir, sade çizgisi yeter. Değilse yalnızca
        /// bu günleri dosyasından okunur: seçilmeyen günün izi haritaya çıkmaz.
        public var days: [String]
    }

    /// `sources` içindeki kayıtlar, ilk günlerine göre sırayla.
    public static func picks(_ sources: [String: Source], _ records: some Sequence<ArchiveRecord>) -> [Pick] {
        var days: [String: [String]] = [:], order: [String] = []
        for (day, s) in sources.sorted(by: { $0.key < $1.key }) {
            guard case .records(let ids) = s else { continue }
            for id in ids {
                if days[id] == nil { order.append(id) }
                days[id, default: []].append(day)
            }
        }
        guard !order.isEmpty else { return [] }
        let long = Dictionary(records.lazy.filter { days[$0.id] != nil }.map { ($0.id, $0.days?.count ?? 1) }) { a, _ in a }
        return order.map { id in
            let mine = days[id] ?? []
            return Pick(id: id, days: (long[id] ?? 1) > mine.count ? mine : [])
        }
    }
}
