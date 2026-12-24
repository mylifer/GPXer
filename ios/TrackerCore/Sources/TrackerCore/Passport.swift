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

    public var provinces: Set<String> { Set(districts.compactMap { $0.components(separatedBy: ", ").last }) }
    /// Yerden gidilen yolun Dünya'nın çevresine oranı.
    public var earth: Double { ground / 40_075_000 }

    public init() {}

    /// `from` dahil, `to` hariç yerel günler ("2026-01-01"); nil: sınır yok.
    /// Aynı gün hem telefonda hem arşivde varsa iki kez sayılmaz: uzun olan
    /// geçerlidir (öbürü günün bir parçasıdır).
    public init(days list: some Sequence<DaySummary>, records: some Sequence<ArchiveRecord>, from: String? = nil, to: String? = nil, timeZone: TimeZone = .current) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        func inside(_ d: String) -> Bool { (from.map { d >= $0 } ?? true) && (to.map { d < $0 } ?? true) }
        var phone: [String: Double] = [:], archive: [String: Double] = [:], undated = 0.0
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
            guard let s = r.start else {
                // Tarihsiz kayıt yalnızca bütün zamanlarda sayılır.
                if from == nil, to == nil { undated += r.distance; districts.formUnion(r.districts) }
                continue
            }
            let day = DayIndex.name(Date(timeIntervalSince1970: s), cal)
            guard inside(day) else { continue }
            archive[day, default: 0] += r.distance
            districts.formUnion(r.districts)
        }
        let all = phone.merging(archive) { max($0, $1) }
        days = all.count
        ground = undated + all.values.reduce(0, +)
        if let b = all.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), b.value > 0 { best = Best(day: b.key, meters: b.value) }
    }
}
