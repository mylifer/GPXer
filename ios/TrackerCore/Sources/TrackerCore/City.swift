import Foundation

/// Bir ilde geçen günler.
public struct City: Identifiable, Equatable, Sendable {
    public struct Day: Equatable, Sendable, Identifiable {
        public var day: String
        /// Günü bilinmeyen çok günlük kaydın son günü.
        public var until: String?
        public var origin: Origin
        public var id: String { until == nil ? day : "\(day)|\(origin)" }
    }
    /// Aralıksız kalınan günler.
    public struct Visit: Equatable, Sendable, Identifiable {
        public var from: String
        public var to: String
        /// Yeniden eskiye.
        public var days: [Day]
        public var id: String { "\(from)|\(days.first?.id ?? "")" }
    }

    public var name: String
    /// Yeniden eskiye.
    public var visits: [Visit]
    /// "İlçe, İl"
    public var districts: Set<String>
    public var id: String { name }
    public var days: Int { visits.reduce(0) { $0 + $1.days.count } }
    public var first: Day? { visits.last?.days.last }
    public var last: Day? { visits.first?.days.first }

    /// Kayıtlı iki gün arasında bundan uzun boşluk varsa ayrı gidiştir.
    static let pause = 7.0 * 86_400

    /// Bütün iller, çok gün geçirilenden aza.
    public static func all(days: [DaySummary], records: [ArchiveRecord], photos: [PhotoDay] = [], long: [String: RecordDays] = [:], timeZone: TimeZone = .current) -> [City] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        func il(_ k: String) -> String { k.components(separatedBy: ", ").last ?? k }
        /// İl → gün → kaynak; ilk yazılan kalır (telefon, kayıt, fotoğraf).
        var known: [String: [String: Origin]] = [:], loose: [String: [Day]] = [:], districts: [String: Set<String>] = [:], every = Set<String>()
        func put(_ day: String, _ list: [String], _ o: Origin) {
            every.insert(day)
            for d in list {
                districts[il(d), default: []].insert(d)
                if known[il(d)]?[day] == nil { known[il(d), default: [:]][day] = o }
            }
        }
        for d in days { put(d.day, d.districts, .phone) }
        for r in records {
            guard let s = First.span(r, cal) else { continue }
            if s.until == nil { put(s.day, r.districts, .record(r.id)) }
            else if let l = long[r.id] { for (d, list) in l.districts { put(d, list, .record(r.id)) } }
            else {
                for d in r.districts { districts[il(d), default: []].insert(d) }
                for n in Set(r.districts.map(il)) { loose[n, default: []].append(Day(day: s.day, until: s.until, origin: .record(r.id))) }
            }
        }
        for p in photos { put(p.day, p.districts, .photo) }
        // Aradaki kayıtlı günde o ilde değilse gidiş bitmiştir.
        let order = Dictionary(uniqueKeysWithValues: every.sorted().enumerated().map { ($1, $0) })
        func time(_ d: String) -> Double {
            let n = d.split(separator: "-").compactMap { Int($0) }
            return n.count == 3 ? cal.date(from: DateComponents(year: n[0], month: n[1], day: n[2]))?.timeIntervalSince1970 ?? 0 : 0
        }
        return districts.map { name, set in
            var visits: [Visit] = [], before: (n: Int, t: Double)?
            for (d, o) in (known[name] ?? [:]).sorted(by: { $0.key < $1.key }) {
                let n = order[d] ?? 0, t = time(d)
                if let b = before, n == b.n + 1, t - b.t <= pause {
                    visits[visits.count - 1].to = d
                    visits[visits.count - 1].days.insert(Day(day: d, origin: o), at: 0)
                } else { visits.append(Visit(from: d, to: d, days: [Day(day: d, origin: o)])) }
                before = (n, t)
            }
            visits += (loose[name] ?? []).map { Visit(from: $0.day, to: $0.until ?? $0.day, days: [$0]) }
            return City(name: name, visits: visits.sorted { ($0.from, $0.id) > ($1.from, $1.id) }, districts: set)
        }.sorted { ($1.days, $0.name) < ($0.days, $1.name) }
    }
}
