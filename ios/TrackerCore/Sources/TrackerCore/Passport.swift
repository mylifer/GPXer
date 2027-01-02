import Foundation

/// Bir dönemin (ay, yıl, bütün zamanlar) pasaportu: telefonun günleri ve
/// bilgisayardan gelen kayıtlar birlikte.
public struct Passport: Equatable, Sendable {
    /// En çok yol gidilen gün.
    public struct Best: Equatable, Sendable {
        public var day: String
        public var meters: Double
    }

    /// Yer yolu (m); uçuş ayrıdır, tek uçuş bütün toplamı ezmesin.
    public private(set) var ground = 0.0
    public private(set) var flight = 0.0
    public private(set) var flights = 0
    public private(set) var seconds = 0.0
    /// Kaydı olan gün sayısı.
    public private(set) var days = 0
    public private(set) var trips = 0
    public private(set) var districts: Set<String> = []
    public private(set) var best: Best?
    /// Gün → yer yolu (m).
    public private(set) var daily: [String: Double] = [:]

    /// Bir günde yerden bundan çok gidilemez (24 saat 125 km/sa): dosyada
    /// ayıklanamamış bir hata vardır, o gün sayılmaz.
    static let limit = 3_000_000.0

    public var provinces: Set<String> { Set(districts.compactMap { $0.components(separatedBy: ", ").last }) }
    /// Yerden gidilen yolun Dünya'nın çevresine oranı.
    public var earth: Double { ground / 40_075_000 }

    public init() {}

    private typealias Part = (id: String, meters: Double, from: Double, to: Double)

    /// Aynı yolun iki kaydı (saat ve telefon, ya da bütün ayın dosyası ile
    /// tek gezi) iki kez sayılmaz: süresi büyük ölçüde örtüşenlerden yalnızca
    /// biri alınır. Birlikte sayılabilenlerin toplamı en uzun olanı geçerlidir;
    /// böylece yeni dosya okununca günün yolu hiç kısalmaz.
    private static func distinct(_ parts: [Part]) -> [Part] {
        guard parts.count > 1 else { return parts }
        let list = parts.sorted { ($0.meters, $0.from, $0.id) > ($1.meters, $1.from, $1.id) }
        func same(_ p: Part, _ k: Part) -> Bool {
            let short = min(p.to - p.from, k.to - k.from)
            return short > 0 && min(p.to, k.to) - max(p.from, k.from) > short / 2
        }
        // İlk deneme en uzundan başlar; çoğu gün bununla biter.
        var best = list.reduce(into: [Part]()) { kept, p in if !kept.contains(where: { same($0, p) }) { kept.append(p) } }
        guard best.count < list.count else { return best }
        var top = best.reduce(0) { $0 + $1.meters }
        var left = [Double](repeating: 0, count: list.count + 1), steps = 0
        for i in list.indices.reversed() { left[i] = left[i + 1] + list[i].meters }
        // Kalanların hepsi eklense bile geçilemeyecek yola girilmez. Üst üste
        // onlarca kayıt olan günde de telefon beklemesin diye adım sınırlıdır.
        func search(_ i: Int, _ kept: [Part], _ sum: Double) {
            steps += 1
            if sum > top { top = sum; best = kept }
            guard i < list.count, steps < 5000, sum + left[i] > top else { return }
            if !kept.contains(where: { same($0, list[i]) }) { search(i + 1, kept + [list[i]], sum + list[i].meters) }
            search(i + 1, kept, sum)
        }
        search(0, [], 0)
        return best
    }

    /// Bir günün ölçülerinin nereden alınacağı: telefonun kendi günü ya da arşiv
    /// kayıtları. Toplamlarla aynı kural: yolu uzun olan geçerlidir.
    public enum Source: Equatable, Sendable { case phone, records([String]) }

    public static func sources(days list: some Sequence<DaySummary>, records: some Sequence<ArchiveRecord>, from: String, to: String, only: Set<String>? = nil, timeZone: TimeZone = .current) -> [String: Source] {
        func inside(_ d: String) -> Bool { d >= from && d < to && only?.contains(d) ?? true }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        var archive: [String: [Part]] = [:], out: [String: Source] = [:], phone: [String: Double] = [:]
        for d in list where inside(d.day) { phone[d.day] = PeriodStats([d]).ground; out[d.day] = .phone }
        for r in records {
            guard let s = r.start else { continue }
            for (day, m) in r.daily(DayIndex.name(Date(timeIntervalSince1970: s), cal)) where inside(day) && m <= limit { archive[day, default: []].append((r.id, m, s, r.end ?? s)) }
        }
        for (day, parts) in archive {
            let kept = distinct(parts)
            if phone[day].map({ $0 < kept.reduce(0) { $0 + $1.meters } }) ?? true { out[day] = .records(kept.map(\.id)) }
        }
        return out
    }

    /// `from` dahil, `to` hariç yerel günler ("2026-01-01"); nil: sınır yok. `only`: içlerinden yalnızca bunlar.
    /// Aynı gün hem telefonda hem arşivde varsa iki kez sayılmaz: uzun olan
    /// geçerlidir (öbürü günün bir parçasıdır).
    public init(days list: some Sequence<DaySummary>, records: some Sequence<ArchiveRecord>, from: String? = nil, to: String? = nil, only: Set<String>? = nil, timeZone: TimeZone = .current) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        func inside(_ d: String) -> Bool { (from.map { d >= $0 } ?? true) && (to.map { d < $0 } ?? true) && only?.contains(d) ?? true }
        var phone: [String: Double] = [:], archive: [String: [Part]] = [:]
        for d in list where inside(d.day) {
            let s = PeriodStats([d])
            phone[d.day] = s.ground
            seconds += s.travelSeconds
            flight += s.modes[.flight]?.meters ?? 0
            flights += s.modes[.flight]?.count ?? 0
            trips += d.trips.count
            districts.formUnion(d.districts)
        }
        for r in records {
            // Saati olmayan dosya gidilmemiş bir rota olabilir: hiç sayılmaz.
            guard r.proves, let s = r.start else { continue }
            var hit = false
            for (day, m) in r.daily(DayIndex.name(Date(timeIntervalSince1970: s), cal)) where inside(day) && m <= Self.limit {
                archive[day, default: []].append((r.id, m, s, r.end ?? s))
                hit = true
            }
            if hit { districts.formUnion(r.districts) }
        }
        let theirs = archive.mapValues { min(Self.limit, Self.distinct($0).reduce(0) { $0 + $1.meters }) }
        let all = phone.merging(theirs) { max($0, $1) }
        daily = all
        days = all.count
        ground = all.values.reduce(0, +)
        if let b = all.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), b.value > 0 { best = Best(day: b.key, meters: b.value) }
    }
}
