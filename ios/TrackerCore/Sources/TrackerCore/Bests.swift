import Foundation

/// Kullanıcının uçları: en kuzey, en güney, evden en uzak… Uçakla üstünden
/// geçilen yer sayılmaz.
public struct Bests: Equatable, Sendable {
    public struct Mark: Equatable, Sendable {
        public var lat: Double
        public var lon: Double
        public var day: String
        /// Çok günlük kaydın son günü.
        public var until: String?
        public var origin: Origin
        /// Evden uzaklık (m); yalnızca `farthest` için.
        public var meters: Double

        public init(lat: Double, lon: Double, day: String, until: String? = nil, origin: Origin, meters: Double = 0) {
            self.lat = lat; self.lon = lon; self.day = day; self.until = until; self.origin = origin; self.meters = meters
        }
    }

    /// Peş peşe günler; iki ucu da dahil.
    public struct Streak: Equatable, Sendable { public var from: String; public var to: String; public var days: Int }

    public private(set) var north: Mark?
    public private(set) var south: Mark?
    public private(set) var east: Mark?
    public private(set) var west: Mark?
    public private(set) var farthest: Mark?

    public init(days: [DaySummary], lines: [String: PackedLines], records: [ArchiveRecord], photos: [PhotoDay] = [], home: (lat: Double, lon: Double)? = nil, timeZone: TimeZone = .current) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        func look(_ la: Double, _ lo: Double, _ mark: (Double, Double) -> Mark) {
            if la > north?.lat ?? -91 { north = mark(la, lo) }
            if la < south?.lat ?? 91 { south = mark(la, lo) }
            if lo > east?.lon ?? -181 { east = mark(la, lo) }
            if lo < west?.lon ?? 181 { west = mark(la, lo) }
            if let h = home {
                let d = TrackerCore.meters(h.lat, h.lon, la, lo)
                if d > farthest?.meters ?? 0 { farthest = mark(la, lo); farthest!.meters = d }
            }
        }
        func scan(_ l: [Double], _ mark: (Double, Double) -> Mark) {
            guard l.count >= 4 else { return }
            for i in stride(from: 0, to: l.count - 1, by: 2) where !Self.flying(l, i) { look(l[i], l[i + 1], mark) }
        }
        // Eskiden yeniye: aynı uca bir daha gidince ilk gidiş kalır.
        for d in days.sorted(by: { $0.day < $1.day }) {
            for l in lines[d.day] ?? [] { scan(l) { Mark(lat: $0, lon: $1, day: d.day, origin: .phone) } }
        }
        for r in records.sorted(by: { ($0.start ?? 0, $0.id) < ($1.start ?? 0, $1.id) }) {
            // Olanaksız gün Pasaport'ta da sayılmaz.
            guard let s = First.span(r, cal), !r.daily(s.day).values.contains(where: { $0 > Passport.limit }) else { continue }
            for l in r.ground { scan(l) { Mark(lat: $0, lon: $1, day: s.day, until: s.until, origin: .record(r.id)) } }
        }
        for p in photos.sorted(by: { $0.day < $1.day }) {
            for s in p.stops { look(s.lat, s.lon) { Mark(lat: $0, lon: $1, day: p.day, origin: .photo) } }
        }
    }

    /// İki yanındaki parça da çok uzun ve düzse nokta havadadır.
    private static func flying(_ l: [Double], _ i: Int) -> Bool {
        func long(_ a: Int, _ b: Int) -> Bool { abs(l[a] - l[b]) + abs(l[a + 1] - l[b + 1]) > 0.05 && meters(l[a], l[a + 1], l[b], l[b + 1]) > Spot.hop }
        return i >= 2 && i + 3 < l.count && long(i - 2, i) && long(i, i + 2)
    }

    /// Ev: adı "Ev" olan yer, yoksa en çok kalınan yer.
    public static func home(_ places: [PlaceVisits]) -> PlaceVisits? {
        if let p = places.first(where: { p in p.place != nil && ["ev", "evim"].contains(Finder.fold(p.name).trimmingCharacters(in: .whitespaces)) }) { return p }
        return places.max { $0.seconds() < $1.seconds() }.flatMap { $0.seconds() >= 43_200 ? $0 : nil }
    }

    /// Bundan az yol gidilen gün yola çıkılmış sayılmaz (m); Pasaport'un günleriyle aynı.
    static let moved = 500.0

    /// Arka arkaya en çok yola çıkılan günler. `daily`: gün → yol (m).
    public static func streak(_ daily: [String: Double]) -> Streak? {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        func number(_ day: String) -> Int? {
            let n = day.split(separator: "-").compactMap { Int($0) }
            return n.count == 3 ? utc.date(from: DateComponents(year: n[0], month: n[1], day: n[2])).map { Int(($0.timeIntervalSince1970 / 86_400).rounded()) } : nil
        }
        var best: Streak?, now: Streak?, last = 0
        for day in daily.filter({ $0.value >= moved }).keys.sorted() {
            guard let n = number(day) else { continue }
            if let s = now, n == last + 1 { now = Streak(from: s.from, to: day, days: s.days + 1) } else { now = Streak(from: day, to: day, days: 1) }
            last = n
            if now!.days > best?.days ?? 0 { best = now }
        }
        return best
    }
}
