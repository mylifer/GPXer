import Foundation

/// Haritada seçilen bir yerin çevresi: "buraya ne zaman geldim?"
public struct Spot: Hashable, Sendable {
    public var lat: Double
    public var lon: Double
    /// m
    public var radius: Double

    /// Seçilebilen yarıçaplar.
    public static let sizes = [100.0, 500, 2000]
    /// Sadeleşmiş izde bundan uzun düz parça uçuştur: altındaki yere gelinmiş sayılmaz.
    static let hop = 10_000.0

    public init(lat: Double, lon: Double, radius: Double = 100) { self.lat = lat; self.lon = lon; self.radius = radius }

    public func contains(_ la: Double, _ lo: Double) -> Bool { meters(lat, lon, la, lo) <= radius }

    /// İz buradan geçiyor mu. `line`: [enlem, boylam, enlem, boylam…]
    public func touches(_ line: [Double]) -> Bool {
        let k = 111_195.0, c = k * cos(lat * .pi / 180)
        guard line.count >= 4 else { return line.count >= 2 && contains(line[0], line[1]) }
        return line.withUnsafeBufferPointer { l in
            var ay = (l[0] - lat) * k, ax = (l[1] - lon) * c
            for i in stride(from: 2, to: l.count - 1, by: 2) {
                let by = (l[i] - lat) * k, bx = (l[i + 1] - lon) * c
                defer { ax = bx; ay = by }
                // Noktaların hemen hepsi burada elenir.
                if ax > radius && bx > radius || ax < -radius && bx < -radius || ay > radius && by > radius || ay < -radius && by < -radius { continue }
                if Self.passes(ax, ay, bx, by, radius) { return true }
            }
            return false
        }
    }

    /// Başlangıç noktası, a–b parçasına `r`'den yakın mı.
    static func passes(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double, _ r: Double) -> Bool {
        let dx = bx - ax, dy = by - ay, l2 = dx * dx + dy * dy
        guard l2 <= hop * hop else { return ax * ax + ay * ay <= r * r || bx * bx + by * by <= r * r }
        let u = l2 > 0 ? max(0, min(1, -(ax * dx + ay * dy) / l2)) : 0, x = ax + u * dx, y = ay + u * dy
        return x * x + y * y <= r * r
    }
}

/// Bir günün ya da olayın hangi kayıttan geldiği.
public enum Origin: Hashable, Sendable { case phone, record(String), photo }

/// Bir yere gelinen gün.
public struct SpotVisit: Identifiable, Equatable, Sendable {
    public var day: String
    /// Çok günlük kaydın son günü: hangi gün gelindiği dosya okununca belli olur.
    public var until: String?
    /// Orada durulan süre; yalnızca telefonun günlerinde bilinir.
    public var seconds = 0.0
    public var origin: Origin
    public var id: String { until == nil ? day : "\(day)|\(origin)" }

    /// Yeniden eskiye; her gün bir kez. Telefonun günü yeğlenir (duruşu da bilir).
    /// - Parameters:
    ///   - lines: telefonun günleri → sade çizgiler
    ///   - exact: çok günlük kayıt → dosyasından bulunan günler
    public static func list(_ spot: Spot, days: [DaySummary], lines: [String: [[Double]]], records: [ArchiveRecord], photos: [PhotoDay] = [], exact: [String: [String]] = [:], timeZone: TimeZone = .current) -> [SpotVisit] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        func name(_ t: Double) -> String { DayIndex.name(Date(timeIntervalSince1970: t), cal) }
        var found: [String: SpotVisit] = [:], spans: [SpotVisit] = []
        for d in days {
            let s = d.stays.filter { spot.contains($0.lat, $0.lon) }.reduce(0) { $0 + $1.to - $1.from }
            if s > 0 || (lines[d.day] ?? []).contains(where: spot.touches) { found[d.day] = SpotVisit(day: d.day, seconds: s, origin: .phone) }
        }
        for r in records {
            guard let start = r.start, r.lines.contains(where: spot.touches) else { continue }
            let a = name(start), b = r.end.map(name) ?? a
            if let days = a == b ? [a] : exact[r.id] {
                for d in days where found[d] == nil { found[d] = SpotVisit(day: d, origin: .record(r.id)) }
            } else { spans.append(SpotVisit(day: a, until: b, origin: .record(r.id))) }
        }
        for p in photos where found[p.day] == nil && p.stops.contains(where: { spot.contains($0.lat, $0.lon) }) { found[p.day] = SpotVisit(day: p.day, origin: .photo) }
        return (Array(found.values) + spans).sorted { ($0.day, $0.id) > ($1.day, $1.id) }
    }
}

extension GPXReader {
    /// Çok günlük dosyada o yere gelinen günler; uçuş sayılmaz.
    public func days(at spot: Spot, timeZone: TimeZone = .current) -> [String] {
        var cal = Calendar(identifier: .gregorian), out = Set<String>()
        cal.timeZone = timeZone
        // Günün adı her noktada değil, gün değişince bulunur.
        var day = (from: 0.0, to: 0.0)
        for piece in Clean.pieces(segments) where !piece.air {
            for (i, p) in piece.points.enumerated() {
                guard let t = p.t, t < day.from || t >= day.to else { continue }
                let q = i > 0 ? piece.points[i - 1] : p
                guard spot.touches([q.lat, q.lon, p.lat, p.lon]) else { continue }
                let date = Date(timeIntervalSince1970: t)
                guard let d = cal.dateInterval(of: .day, for: date) else { continue }
                day = (d.start.timeIntervalSince1970, d.end.timeIntervalSince1970)
                out.insert(DayIndex.name(date, cal))
            }
        }
        return out.sorted()
    }
}

/// Bir ilçeye, ile ya da ülkeye ilk gidiş.
public struct First: Identifiable, Equatable, Sendable {
    public var name: String
    public var day: String
    /// Çok günlük kaydın son günü: gidiş bu ikisinin arasındadır.
    public var until: String?
    public var origin: Origin
    public var id: String { name }

    public init(name: String, day: String, until: String? = nil, origin: Origin) { self.name = name; self.day = day; self.until = until; self.origin = origin }

    /// Her adın en eskisi; yeniden eskiye.
    public static func earliest(_ all: some Sequence<First>) -> [First] {
        var out: [String: First] = [:]
        for f in all {
            // Aynı gün başlayanlardan günü kesin olan geçerlidir.
            if let o = out[f.name], (o.day, o.until ?? "") <= (f.day, f.until ?? "") { continue }
            out[f.name] = f
        }
        return out.values.sorted { ($1.day, $0.name) < ($0.day, $1.name) }
    }

    /// Kaydın ilk ve (birden çok günse) son günü; tarihsizse nil.
    public static func span(_ r: ArchiveRecord, _ cal: Calendar) -> (day: String, until: String?)? {
        guard let s = r.start else { return nil }
        let a = DayIndex.name(Date(timeIntervalSince1970: s), cal), b = DayIndex.name(Date(timeIntervalSince1970: r.end ?? s), cal)
        return (a, b > a ? b : nil)
    }

    /// İlçeler: "İlçe, İl".
    public static func districts(days: [DaySummary], records: [ArchiveRecord], photos: [PhotoDay] = [], long: [String: RecordDays] = [:], timeZone: TimeZone = .current) -> [First] {
        var cal = Calendar(identifier: .gregorian), all: [First] = []
        cal.timeZone = timeZone
        for d in days { all += d.districts.map { First(name: $0, day: d.day, origin: .phone) } }
        for p in photos { all += p.districts.map { First(name: $0, day: p.day, origin: .photo) } }
        for r in records {
            guard !r.districts.isEmpty, let s = span(r, cal) else { continue }
            // Dosyası okunan uzun kayıtta gün kesindir.
            if s.until != nil, let l = long[r.id] {
                for (d, list) in l.districts { all += list.map { First(name: $0, day: d, origin: .record(r.id)) } }
                continue
            }
            all += r.districts.map { First(name: $0, day: s.day, until: s.until, origin: .record(r.id)) }
        }
        return earliest(all)
    }

    /// İlçelerin ilk gidişlerinden iller.
    public static func provinces(_ districts: [First]) -> [First] {
        earliest(districts.map { var f = $0; f.name = f.name.components(separatedBy: ", ").last ?? f.name; return f })
    }
}
