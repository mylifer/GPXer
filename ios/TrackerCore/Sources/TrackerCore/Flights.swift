import Foundation

/// Bir uçuşun iki ucu. Saatler bilinmeyebilir (sadeleşmiş izde yoktur).
public struct Hop: Codable, Equatable, Sendable {
    public var lat: Double, lon: Double, toLat: Double, toLon: Double
    public var from: Double?, to: Double?
    public var meters: Double { TrackerCore.meters(lat, lon, toLat, toLon) }

    /// Kesintisiz bir parça: iki ucu ve uçuş olup olmadığı.
    struct Leg {
        var lat: Double, lon: Double, toLat: Double, toLon: Double
        var from: Double?, to: Double?
        var air = false
    }

    /// Kayıtta boşluk olan uçuş en az bu kadar sürer (m).
    static let far = 150_000.0

    /// Uçuş parçaları ve iki havalimanı arasındaki boşluklar. Peş peşe gelenler tek uçuştur.
    static func find(_ legs: [Leg], _ airports: Airports?) -> [Hop] {
        var out: [Hop] = [], open: Hop?
        func close() { if let o = open, o.meters >= 50_000 { out.append(o) }; open = nil }
        for (i, l) in legs.enumerated() {
            if i > 0 {
                let p = legs[i - 1], d = TrackerCore.meters(p.toLat, p.toLon, l.lat, l.lon)
                // Uçakta GPS kesilir: uçuşa bitişik boşluk da uçuştur.
                if d > 20_000 && (p.air || l.air) || flown(p, l, d, airports) {
                    let h = Hop(lat: p.toLat, lon: p.toLon, toLat: l.lat, toLon: l.lon, from: p.to, to: l.from)
                    open = open.map { join($0, h) } ?? h
                } else if !(p.air && l.air) { close() }
            }
            if l.air {
                let h = Hop(lat: l.lat, lon: l.lon, toLat: l.toLat, toLon: l.toLon, from: l.from, to: l.to)
                open = open.map { join($0, h) } ?? h
            } else { close() }
        }
        close()
        return out
    }

    private static func join(_ a: Hop, _ b: Hop) -> Hop { Hop(lat: a.lat, lon: a.lon, toLat: b.toLat, toLon: b.toLon, from: a.from, to: b.to ?? a.to) }

    /// Boşluk uçuş mu: yerden yetişilemeyecek kadar hızlı, ya da iki ucu da
    /// havalimanında ve süresi uçuşa uyuyor.
    private static func flown(_ a: Leg, _ b: Leg, _ d: Double, _ airports: Airports?) -> Bool {
        guard d > far else { return false }
        if let x = a.to, let y = b.from {
            guard y > x else { return false }
            if d / (y - x) > 83 { return true }
            if y - x > d / 120 + 18_000 { return false }
        }
        guard let p = airports?.nearest(lat: a.toLat, lon: a.toLon, within: 5000), let q = airports?.nearest(lat: b.lat, lon: b.lon, within: 5000) else { return false }
        return p != q
    }
}

extension ArchiveRecord {
    /// Uçuş parçası mı: sadeleşince uzun, düz ve seyrek noktalı kalır.
    func isAir(_ l: [Double]) -> Bool {
        guard air != nil, l.count >= 4 else { return false }
        let net = meters(l[0], l[1], l[l.count - 2], l[l.count - 1])
        guard net >= 50_000 else { return false }
        var path = 0.0
        for i in stride(from: 2, to: l.count - 1, by: 2) { path += meters(l[i - 2], l[i - 1], l[i], l[i + 1]) }
        return path / Double(l.count / 2 - 1) > 1000 && path < 1.4 * net
    }

    /// Yerdeki izler.
    public var ground: [[Double]] { air == nil ? lines : lines.filter { !isAir($0) } }

    func hops(_ airports: Airports?) -> [Hop] {
        Hop.find(lines.filter { $0.count >= 4 }.map { l in
            Hop.Leg(lat: l[0], lon: l[1], toLat: l[l.count - 2], toLon: l[l.count - 1], air: isAir(l))
        }, airports)
    }
}

/// Çok günlük dosyadan bir kez okunan: hangi gün hangi ilçede, uçuşlar ne zaman.
public struct RecordDays: Codable, Equatable, Sendable {
    /// Yerel gün → ilçeler
    public var districts: [String: [String]]
    public var hops: [Hop]
}

extension GPXReader {
    public func days(districts d: Districts?, airports: Airports?, timeZone: TimeZone = .current) -> RecordDays {
        var cal = Calendar(identifier: .gregorian), found: [String: Set<String>] = [:], day = (from: 0.0, to: 0.0, name: "")
        cal.timeZone = timeZone
        let pieces = Clean.pieces(segments)
        for p in pieces where !p.air {
            var last: Point?
            for q in p.points {
                guard let t = q.t else { continue }
                let new = t < day.from || t >= day.to
                guard new || last.map({ meters($0.lat, $0.lon, q.lat, q.lon) >= 400 }) ?? true else { continue }
                last = q
                if new {
                    let date = Date(timeIntervalSince1970: t)
                    guard let i = cal.dateInterval(of: .day, for: date) else { continue }
                    day = (i.start.timeIntervalSince1970, i.end.timeIntervalSince1970, DayIndex.name(date, cal))
                }
                if let n = d?.name(lat: q.lat, lon: q.lon) { found[day.name, default: []].insert(n) }
            }
        }
        let legs = pieces.filter { $0.points.count > 1 }.map { p -> Hop.Leg in
            let a = p.points[0], z = p.points[p.points.count - 1]
            return Hop.Leg(lat: a.lat, lon: a.lon, toLat: z.lat, toLon: z.lon, from: a.t, to: z.t, air: p.air)
        }
        return RecordDays(districts: found.mapValues { $0.sorted() }, hops: Hop.find(legs, airports))
    }
}

/// Kullanıcının bir uçuşu.
public struct Flight: Identifiable, Equatable, Sendable {
    public struct End: Equatable, Sendable {
        public var lat: Double
        public var lon: Double
        /// 10 km içindeki havalimanı; telefon uçaktan sonra geç açıldıysa bilinmez.
        public var airport: Airport?
        var key: String { airport?.iata ?? "\(Int(lat.rounded())),\(Int(lon.rounded()))" }
    }

    public var day: String
    /// Çok günlük kaydın son günü; dosyası okununca gün kesinleşir.
    public var until: String?
    public var from: End
    public var to: End
    public var meters: Double
    /// Bilinen süre (sn).
    public var seconds: Double?
    public var origin: Origin
    public var id: String { "\(day)|\(from.key)|\(to.key)" }

    /// Bütün uçuşlar, yeniden eskiye; aynı günün aynı uçuşu bir kez.
    /// - Parameter long: çok günlük kayıt → dosyasından okunan günler
    public static func list(days: [DaySummary], lines: [String: [[Double]]], records: [ArchiveRecord], long: [String: RecordDays] = [:], airports: Airports?, timeZone: TimeZone = .current) -> [Flight] {
        var cal = Calendar(identifier: .gregorian), out: [Flight] = [], line: [(leg: Hop.Leg, origin: Origin)] = []
        cal.timeZone = timeZone
        func add(_ h: Hop, _ day: String, _ until: String?, _ o: Origin) {
            func end(_ la: Double, _ lo: Double) -> End { End(lat: la, lon: lo, airport: airports?.nearest(lat: la, lon: lo)) }
            let a = end(h.lat, h.lon), b = end(h.toLat, h.toLon)
            guard a.key != b.key else { return }
            let s = h.from.flatMap { x in h.to.map { $0 - x } }
            out.append(Flight(day: day, until: until, from: a, to: b, meters: h.meters, seconds: s.flatMap { $0 > 600 && $0 < 72_000 ? $0 : nil }, origin: o))
        }
        for d in days {
            for t in d.trips where t.mode == .flight {
                guard let p = t.ends, p.count == 4 else { continue }
                add(Hop(lat: p[0], lon: p[1], toLat: p[2], toLon: p[3], from: t.from, to: t.to), d.day, nil, .phone)
            }
            let l = (lines[d.day] ?? []).filter { $0.count >= 4 }, t = d.trips.map { ($0.from, $0.to) } + d.stays.map { ($0.from, $0.to) }
            if let a = l.first, let z = l.last, let x = t.map(\.0).min(), let y = t.map(\.1).max() {
                line.append((Hop.Leg(lat: a[0], lon: a[1], toLat: z[z.count - 2], toLon: z[z.count - 1], from: x, to: y), .phone))
            }
        }
        for r in records {
            guard let s = First.span(r, cal) else { continue }
            if let l = long[r.id] {
                for h in l.hops { add(h, h.from.map { DayIndex.name(Date(timeIntervalSince1970: $0), cal) } ?? s.day, nil, .record(r.id)) }
            } else { for h in r.hops(airports) { add(h, s.day, s.until, .record(r.id)) } }
            let l = r.lines.filter { $0.count >= 4 }
            if let a = l.first, let z = l.last { line.append((Hop.Leg(lat: a[0], lon: a[1], toLat: z[z.count - 2], toLon: z[z.count - 1], from: r.start, to: r.end ?? r.start), .record(r.id))) }
        }
        // Uçakta kayıt kesilir: bir kaydın sonu ile sonrakinin başı arasındaki uçuş.
        var prev: (leg: Hop.Leg, origin: Origin)?
        for x in line.sorted(by: { ($0.leg.from ?? 0, $0.leg.to ?? 0) < ($1.leg.from ?? 0, $1.leg.to ?? 0) }) {
            guard let p = prev else { prev = x; continue }
            if (x.leg.from ?? 0) > (p.leg.to ?? 0) {
                for h in Hop.find([p.leg, x.leg], airports) { add(h, DayIndex.name(Date(timeIntervalSince1970: p.leg.to ?? 0), cal), nil, p.origin) }
            }
            if (x.leg.to ?? 0) >= (p.leg.to ?? 0) { prev = x }
        }
        // Günü kesin olan, sonra telefonunki yeğlenir.
        var seen = Set<String>()
        let best = out.enumerated().sorted { ($0.element.until == nil ? 0 : 1, $0.offset) < ($1.element.until == nil ? 0 : 1, $1.offset) }.map(\.element)
        return best.filter { seen.insert($0.id).inserted }.sorted { ($0.day, $0.id) > ($1.day, $1.id) }
    }
}
