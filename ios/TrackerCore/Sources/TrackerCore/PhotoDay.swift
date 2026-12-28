import Foundation

/// Bir fotoğrafın çekildiği yer ve an.
public struct PhotoPoint: Equatable, Sendable {
    public var t: Double
    public var lat: Double
    public var lon: Double
    public init(t: Double, lat: Double, lon: Double) { self.t = t; self.lat = lat; self.lon = lon }
}

/// Fotoğraflardan bilinen gün: iz değil, yalnızca fotoğraf çekilen yerler.
/// Toplamlara (km, Pasaport) katılmaz.
public struct PhotoDay: Codable, Equatable, Identifiable, Sendable {
    public struct Stop: Codable, Equatable, Sendable {
        public var lat: Double
        public var lon: Double
        public var from: Double
        public var to: Double
        public var count: Int
        /// "İlçe, İl"
        public var district: String?
        /// Yurt dışındaysa ülke kodu.
        public var country: String?
    }

    public var day: String
    public var stops: [Stop]
    public var id: String { day }
    public var count: Int { stops.reduce(0) { $0 + $1.count } }
    public var districts: [String] { Self.once(stops.compactMap(\.district)) }
    public var countries: [String] { Self.once(stops.compactMap(\.country)) }

    /// Bundan yakın fotoğraflar tek yerdir (m).
    static let near = 300.0

    private static func once(_ l: [String]) -> [String] {
        var seen = Set<String>()
        return l.filter { seen.insert($0).inserted }
    }

    /// Yeniden eskiye.
    public static func build(_ points: [PhotoPoint], districts: Districts?, countries: Districts?, timeZone: TimeZone = .current) -> [PhotoDay] {
        var cal = Calendar(identifier: .gregorian), out: [PhotoDay] = [], end = -Double.infinity
        cal.timeZone = timeZone
        // Konumu bozuk fotoğrafların çoğu tam sıfır noktasındadır.
        let good = points.filter { $0.t.isFinite && $0.t > 0 && abs($0.lat) <= 90 && abs($0.lon) <= 180 && (abs($0.lat) > 0.01 || abs($0.lon) > 0.01) }
        for p in good.sorted(by: { $0.t < $1.t }) {
            if p.t >= end {
                let d = Date(timeIntervalSince1970: p.t)
                end = cal.dateInterval(of: .day, for: d)?.end.timeIntervalSince1970 ?? p.t + 1
                out.append(PhotoDay(day: DayIndex.name(d, cal), stops: []))
            }
            let i = out.count - 1
            if let s = out[i].stops.last, meters(s.lat, s.lon, p.lat, p.lon) <= near {
                out[i].stops[out[i].stops.count - 1].to = p.t
                out[i].stops[out[i].stops.count - 1].count += 1
            } else { out[i].stops.append(Stop(lat: p.lat, lon: p.lon, from: p.t, to: p.t, count: 1)) }
        }
        var known: [SIMD2<Int32>: (String?, String?)] = [:]
        for i in out.indices {
            out[i].stops = possible(out[i].stops)
            for j in out[i].stops.indices {
                let s = out[i].stops[j], key = SIMD2(Int32((s.lat * 1000).rounded()), Int32((s.lon * 1000).rounded()))
                let n = known[key] ?? name(s.lat, s.lon, districts, countries)
                known[key] = n
                (out[i].stops[j].district, out[i].stops[j].country) = n
            }
        }
        return out.reversed()
    }

    private static func name(_ la: Double, _ lo: Double, _ d: Districts?, _ c: Districts?) -> (String?, String?) {
        if let n = d?.name(lat: la, lon: lo) { return (n, nil) }
        if let k = c?.name(lat: la, lon: lo), k != "TR" { return (nil, k) }
        return (d?.nearestName(lat: la, lon: lo), nil)
    }

    /// Başkasının gönderdiği fotoğraf onun yerini taşır: aynı gün uçakla bile
    /// yetişilemeyecek iki yerden az fotoğraflı olan atılır.
    static func possible(_ stops: [Stop]) -> [Stop] {
        var s = stops, i = 1
        while i < s.count {
            let a = s[i - 1], b = s[i], d = meters(a.lat, a.lon, b.lat, b.lon)
            if d > 50_000, d / max(60, b.from - a.to) > 300 {
                s.remove(at: a.count < b.count ? i - 1 : i)
                i = max(1, i - 1)
            } else { i += 1 }
        }
        return s
    }

    /// Gidildi sayılacak günler: başkasından gelen tek fotoğraf (ya da aynı anda
    /// gelen birkaçı) bir ilçeyi, ülkeyi gezilmiş yapmasın. Bir yerin adı ancak
    /// orada en az on dakika arayla çekilmiş iki fotoğraf varsa kalır.
    public static func proven(_ all: [PhotoDay]) -> [PhotoDay] {
        var spans: [String: (Double, Double)] = [:]
        for s in all.flatMap(\.stops) {
            for n in [s.district, s.country].compactMap({ $0 }) { let o = spans[n]; spans[n] = (min(o?.0 ?? s.from, s.from), max(o?.1 ?? s.to, s.to)) }
        }
        func sure(_ n: String?) -> String? { n.flatMap { k in spans[k].map { $0.1 - $0.0 >= 600 } ?? false ? k : nil } }
        return all.compactMap { d in
            var d = d
            d.stops = d.stops.compactMap { var s = $0; s.district = sure(s.district); s.country = sure(s.country); return s.district == nil && s.country == nil ? nil : s }
            return d.stops.isEmpty ? nil : d
        }
    }

    /// Kaydı olmayan günler. Aylar süren kaydın yol alınmayan günleri kayıtsız sayılır.
    public static func gaps(_ all: [PhotoDay], phone: Set<String>, byDay: [String: [ArchiveRecord]]) -> [PhotoDay] {
        all.filter { p in !p.stops.isEmpty && !phone.contains(p.day) && !(byDay[p.day] ?? []).contains { r in (r.days?.count ?? 1) < 2 || r.days?[p.day] != nil } }
    }
}
