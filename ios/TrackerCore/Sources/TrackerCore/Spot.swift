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

    /// İzin yalnızca buradan geçen kısımları: çembere girmeden önceki ve çıktıktan
    /// sonraki `reach` metreyle. Aylar süren kaydın bütün şehirdeki yolu çizilmesin.
    public func near(_ line: [Double]) -> [[Double]] {
        guard line.count >= 4 else { return [] }
        let k = 111_195.0, c = k * cos(lat * .pi / 180), reach = max(1000, 2 * radius), n = line.count / 2
        func at(_ i: Int) -> (x: Double, y: Double) { ((line[2 * i + 1] - lon) * c, (line[2 * i] - lat) * k) }
        var along = [0.0], spans: [(from: Double, to: Double)] = []
        along.reserveCapacity(n)
        var a = at(0)
        for i in 1..<n {
            let b = at(i), s = along[i - 1], dx = b.x - a.x, dy = b.y - a.y, l = hypot(dx, dy)
            along.append(s + l)
            defer { a = b }
            if min(a.x, b.x) > radius || max(a.x, b.x) < -radius || min(a.y, b.y) > radius || max(a.y, b.y) < -radius { continue }
            guard Self.passes(a.x, a.y, b.x, b.y, radius) else { continue }
            // Parçanın çember içinde kalan aralığı.
            let mid = l > 0 ? -(a.x * dx + a.y * dy) / l : 0, off = max(0, a.x * a.x + a.y * a.y - mid * mid), half = max(0, radius * radius - off).squareRoot()
            let from = s + max(0, min(l, mid - half)) - reach, to = s + max(0, min(l, mid + half)) + reach
            if let last = spans.last, from <= last.to { spans[spans.count - 1].to = max(last.to, to) } else { spans.append((from, to)) }
        }
        var out: [[Double]] = [], i = 1
        for w in spans {
            var piece: [Double] = []
            func add(_ s: Double) {
                let l = along[i] - along[i - 1], u = l > 0 ? max(0, min(1, (s - along[i - 1]) / l)) : 0
                piece += [line[2 * i - 2] + u * (line[2 * i] - line[2 * i - 2]), line[2 * i - 1] + u * (line[2 * i + 1] - line[2 * i - 1])]
            }
            while i < n - 1, along[i] <= w.from { i += 1 }
            add(w.from)
            while i < n - 1, along[i] < w.to { piece += [line[2 * i], line[2 * i + 1]]; i += 1 }
            add(w.to)
            out.append(piece)
        }
        return out
    }

    /// Buraya girilip çıkılan anlar. Ölçümler seyrekse an, hızla orantılı bulunur.
    public func times(_ line: [(t: Double, lat: Double, lon: Double)]) -> [SpotTime] {
        let k = 111_195.0, c = k * cos(lat * .pi / 180)
        var out: [SpotTime] = []
        guard var a = line.first else { return [] }
        if line.count == 1 { return contains(a.lat, a.lon) ? [SpotTime(from: a.t, to: a.t)] : [] }
        for b in line.dropFirst() {
            defer { a = b }
            let ax = (a.lon - lon) * c, ay = (a.lat - lat) * k, bx = (b.lon - lon) * c, by = (b.lat - lat) * k
            guard b.t >= a.t, Self.passes(ax, ay, bx, by, radius) else { continue }
            let dx = bx - ax, dy = by - ay, l = hypot(dx, dy)
            var from = a.t, to = b.t
            if l > 0 {
                let mid = -(ax * dx + ay * dy) / l, half = max(0, radius * radius - max(0, ax * ax + ay * ay - mid * mid)).squareRoot()
                from = a.t + (b.t - a.t) * max(0, min(1, (mid - half) / l))
                to = a.t + (b.t - a.t) * max(0, min(1, (mid + half) / l))
            }
            out.append(SpotTime(from: from, to: to))
        }
        return SpotTime.merged(out)
    }

    /// Telefonun gününde; `air`: uçuşlar, altındaki yere gelinmiş sayılmaz.
    public func times(_ track: [Segment], air: [SpotTime] = []) -> [SpotTime] {
        SpotTime.merged(track.flatMap { s in
            times(s.points.filter { p in !air.contains { p.t > $0.from && p.t < $0.to } }.map { ($0.t, $0.lat, $0.lon) })
        })
    }

    /// Başlangıç noktası, a–b parçasına `r`'den yakın mı.
    static func passes(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double, _ r: Double) -> Bool {
        let dx = bx - ax, dy = by - ay, l2 = dx * dx + dy * dy
        guard l2 <= hop * hop else { return ax * ax + ay * ay <= r * r || bx * bx + by * by <= r * r }
        let u = l2 > 0 ? max(0, min(1, -(ax * dx + ay * dy) / l2)) : 0, x = ax + u * dx, y = ay + u * dy
        return x * x + y * y <= r * r
    }
}

/// Bir yerde bulunulan aralık.
public struct SpotTime: Equatable, Sendable {
    public var from: Double
    public var to: Double
    public init(from: Double, to: Double) { self.from = from; self.to = to }

    /// Çemberin kenarında gidip gelmek ayrı ayrı geliş sayılmaz: 10 dakikadan kısa ara birleşir.
    public static func merged(_ all: [SpotTime]) -> [SpotTime] {
        var out: [SpotTime] = []
        for x in all.sorted(by: { $0.from < $1.from }) {
            if let l = out.last, x.from - l.to < 600 { out[out.count - 1].to = max(l.to, x.to) } else { out.append(x) }
        }
        return out
    }

    /// Yalnızca o güne düşen kısımlar.
    public static func within(_ all: [SpotTime], from: Double, to: Double) -> [SpotTime] {
        all.compactMap { $0.to < from || $0.from >= to ? nil : SpotTime(from: max($0.from, from), to: min($0.to, to)) }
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
    /// Durulan ya da fotoğraf çekilen saatler. Yalnızca geçilen yerin saati izden
    /// ya da dosyadan bulunur (`Spot.times`), burada boştur.
    public var times: [SpotTime] = []
    public var id: String { until == nil ? day : "\(day)|\(origin)" }

    /// Yeniden eskiye; her gün bir kez. Telefonun günü yeğlenir (duruşu da bilir).
    /// - Parameters:
    ///   - lines: telefonun günleri → sade çizgiler
    ///   - exact: çok günlük kayıt → dosyasından bulunan günler
    public static func list(_ spot: Spot, days: [DaySummary], lines: [String: PackedLines], records: [ArchiveRecord], photos: [PhotoDay] = [], exact: [String: [String]] = [:], timeZone: TimeZone = .current) -> [SpotVisit] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        var found: [String: SpotVisit] = [:], spans: [SpotVisit] = []
        for d in days {
            let stays = d.stays.filter { spot.contains($0.lat, $0.lon) }, s = stays.reduce(0) { $0 + $1.to - $1.from }
            if s > 0 || (lines[d.day] ?? []).contains(where: spot.touches) { found[d.day] = SpotVisit(day: d.day, seconds: s, origin: .phone, times: s > 0 ? SpotTime.merged(stays.map { SpotTime(from: $0.from, to: $0.to) }) : []) }
        }
        for r in records {
            guard let s = First.span(r, cal), r.ground.contains(where: spot.touches) else { continue }
            if let days = s.until == nil ? [s.day] : exact[r.id] {
                for d in days where found[d] == nil { found[d] = SpotVisit(day: d, origin: .record(r.id)) }
            } else { spans.append(SpotVisit(day: s.day, until: s.until, origin: .record(r.id))) }
        }
        for p in photos where found[p.day] == nil {
            let here = p.stops.filter { spot.contains($0.lat, $0.lon) }
            if !here.isEmpty { found[p.day] = SpotVisit(day: p.day, origin: .photo, times: SpotTime.merged(here.map { SpotTime(from: $0.from, to: $0.to) })) }
        }
        return (Array(found.values) + spans).sorted { ($0.day, $0.id) > ($1.day, $1.id) }
    }
}

extension GPXReader {
    /// Dosyada o yerde bulunulan saatler; uçuş ve saatsiz nokta sayılmaz.
    public func times(at spot: Spot) -> [SpotTime] {
        SpotTime.merged(Clean.pieces(segments).filter { !$0.air }.flatMap { p in spot.times(p.points.compactMap { q in q.t.map { ($0, q.lat, q.lon) } }) })
    }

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

    /// Kaydın ilk ve (birden çok günse) son günü; tarihsizse nil. Gece yarısını
    /// geçen kısa kayıt başladığı günündür.
    public static func span(_ r: ArchiveRecord, _ cal: Calendar) -> (day: String, until: String?)? {
        guard r.proves, let s = r.start else { return nil }
        let a = DayIndex.name(Date(timeIntervalSince1970: s), cal), b = DayIndex.name(Date(timeIntervalSince1970: r.end ?? s), cal)
        return (a, b > a && (r.end ?? s) - s >= 43_200 ? b : nil)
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
