import Foundation

/// Bir günün, kaydın ya da ayın hız, süre, rakım ve nabız ölçüleri. Günler
/// birbirine eklenebilir (`+=`): ayın ölçüleri günlerinkinden çıkar.
public struct TrackMetrics: Codable, Equatable, Sendable {
    public var points = 0
    /// Hareket halinde gidilen yol (m) ve süresi (sn); uçuş sayılmaz.
    public var meters = 0.0
    public var moving = 0.0
    /// m/sn
    public var maxSpeed: Double?
    public var maxSpeedAt: Double?
    public var gain = 0.0
    public var loss = 0.0
    public var minEle: Double?
    public var maxEle: Double?
    public var maxEleAt: Double?
    public var hrSum = 0.0
    public var hrCount = 0
    public var hrMax: Double?
    public var start: Double?
    public var end: Double?

    public init() {}

    /// Hareket halindeki ortalama hız (m/sn); durulan süre sayılmaz.
    public var averageSpeed: Double? { moving >= 30 && meters >= 50 ? meters / moving : nil }
    public var averageHeart: Double? { hrCount > 0 ? hrSum / Double(hrCount) : nil }
    /// Başlangıçla bitiş arasında durulan süre (sn).
    public var paused: Double? {
        guard let a = start, let b = end, b > a else { return nil }
        return max(0, b - a - moving)
    }

    public static func += (a: inout TrackMetrics, b: TrackMetrics) {
        a.points += b.points
        a.meters += b.meters
        a.moving += b.moving
        if let v = b.maxSpeed { a.fast(v, b.maxSpeedAt) }
        a.gain += b.gain
        a.loss += b.loss
        if let e = b.minEle { a.height(e, nil) }
        if let e = b.maxEle { a.height(e, b.maxEleAt) }
        a.hrSum += b.hrSum
        a.hrCount += b.hrCount
        if let h = b.hrMax { a.hrMax = max(a.hrMax ?? h, h) }
        if let s = b.start { a.start = min(a.start ?? s, s) }
        if let e = b.end { a.end = max(a.end ?? e, e) }
    }

    mutating func fast(_ v: Double, _ t: Double?) {
        if v > maxSpeed ?? 0 { maxSpeed = v; maxSpeedAt = t }
    }

    mutating func height(_ e: Double, _ t: Double?) {
        minEle = min(minEle ?? e, e)
        if e > maxEle ?? -.infinity { maxEle = e; maxEleAt = t }
    }
}

/// Bir izin ayrıntıları: gün gün ölçüler ve çizilecek kısa kesit.
public struct TrackDetail: Codable, Equatable, Sendable {
    /// Kesitin bir noktası: baştan beri yol (km), rakım (m), hız (km/sa),
    /// oradan geçilen an (sn; tarihsiz izde yok).
    public struct Sample: Codable, Equatable, Sendable {
        public var km: Double
        public var ele: Double?
        public var speed: Double?
        public var t: Double?
    }

    /// Yerel gün → ölçüler; tarihsiz izde anahtar boştur.
    public private(set) var days: [String: TrackMetrics] = [:]
    /// En çok `samples` nokta: uzun iz de telefonda anında çizilir.
    public private(set) var profile: [Sample] = []
    /// Kaydın kendi ekranında çizilen ayrıntılı çizgi (bkz. `ArchiveRecord.lines`);
    /// aylar süren dosyada boştur, sade çizgi kalır.
    public var lines: [[Double]]?

    public var total: TrackMetrics { days.values.reduce(into: TrackMetrics()) { $0 += $1 } }

    /// Hesap değişince artırılır: saklanan ayrıntılar yeniden çıkarılır.
    public static let rule = 3
    static let samples = 120
    /// Bundan yavaş (1,8 km/sa) hareket sayılmaz; masaüstündeki eşik.
    static let slow = 0.5
    /// Bundan küçük yükseklik oynamaları gürültüdür; masaüstündeki eşik.
    static let climb = 3.0
    /// En yüksek hız en az bu kadar sürmüş olmalı (sn).
    static let window = 10.0

    /// Telefonun günü.
    public init(_ track: [Segment], timeZone: TimeZone = .current) {
        self.init(pieces: track.map { $0.points.map { GPXReader.Point(lat: $0.lat, lon: $0.lon, t: $0.t, ele: $0.ele.map(Float.init), hr: $0.hr.map(Float.init)) } }.flatMap(Clean.pieces), timeZone: timeZone)
    }

    init(pieces: [Clean.Piece], timeZone: TimeZone) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        // Günün adı her noktada değil, gün değişince bulunur.
        var day = (from: 0.0, to: 0.0, name: ""), now = TrackMetrics(), all: [String: TrackMetrics] = [:]
        func turn(_ t: Double?) {
            guard let t, t < day.from || t >= day.to, let i = cal.dateInterval(of: .day, for: Date(timeIntervalSince1970: t)) else { return }
            if now != TrackMetrics() { all[day.name, default: TrackMetrics()] += now }
            now = TrackMetrics()
            day = (i.start.timeIntervalSince1970, i.end.timeIntervalSince1970, DayIndex.name(i.start, cal))
        }

        // Uçağın yükseldiği ve alçaldığı kısım da tırmanış sayılmaz.
        let flights = pieces.filter(\.air).compactMap { p -> (Double, Double)? in
            guard let a = p.points.first?.t, let b = p.points.last?.t else { return nil }
            return (min(a, b) - 1800, max(a, b) + 1800)
        }
        // Pistteki ve kalkıştan hemen sonraki hız da uçağındır.
        func plane(_ v: Double, _ t: Double?) -> Bool { v > 30 && (t.map { t in flights.contains { t > $0.0 + 1200 && t < $0.1 - 1200 } } ?? false) }
        func height(_ p: GPXReader.Point) -> Double? {
            guard let e = p.ele.map(Double.init), e > -500, e < 9000 else { return nil }
            if e > 3000, let t = p.t, flights.contains(where: { t > $0.0 && t < $0.1 }) { return nil }
            return e
        }
        // Yüksekliği bilmeyen cihazlar her noktaya 0 yazar.
        let flat = !pieces.contains { $0.points.contains { ($0.ele ?? 0) != 0 } }

        var steps: [Step] = [], path = 0.0
        for piece in pieces where !piece.air {
            let p = piece.points
            var level: Double?, kept = p[0], leave = p[0]
            for (i, x) in p.enumerated() {
                turn(x.t)
                now.points += 1
                if let t = x.t { now.start = min(now.start ?? t, t); now.end = max(now.end ?? t, t) }
                if let h = x.hr.map(Double.init), h > 0 { now.hrSum += h; now.hrCount += 1; now.hrMax = max(now.hrMax ?? h, h) }
                let e = flat ? nil : height(x)
                if let e {
                    now.height(e, x.t)
                    if let l = level {
                        if e - l >= Self.climb { now.gain += e - l; level = e } else if l - e >= Self.climb { now.loss += l - e; level = e }
                    } else { level = e }
                }
                if i == 0 { steps.append(Step(at: path, d: 0, dt: 0, ele: e, t: x.t)); continue }
                // Durulan yerdeki titreme hareket sayılmasın: 15 m'lik adımlarla bakılır.
                let d = meters(kept.lat, kept.lon, x.lat, x.lon)
                if d < 5 { leave = x }
                guard d >= 15 else { continue }
                path += d
                var from = kept, step = d
                // Işıkta ya da evde beklenen süre adıma katılmaz.
                if let a = kept.t, let b = leave.t, b - a > 10 { from = leave; step = meters(leave.lat, leave.lon, x.lat, x.lon) }
                var dt = 0.0
                if let a = from.t, let b = x.t, b >= a, b - a <= 600, b == a || step / (b - a) >= Self.slow && !plane(step / (b - a), b) {
                    dt = b - a
                    now.meters += step
                    now.moving += dt
                }
                steps.append(Step(at: path, d: step, dt: dt, ele: e, t: x.t))
                kept = x; leave = x
            }
            for (v, t) in Self.peaks(p, cal, skip: plane) {
                if t >= day.from && t < day.to || day.name.isEmpty { now.fast(v, t) } else {
                    all[DayIndex.name(Date(timeIntervalSince1970: t), cal), default: TrackMetrics()].fast(v, t)
                }
            }
        }
        if now != TrackMetrics() { all[day.name, default: TrackMetrics()] += now }
        days = all
        profile = Self.sampled(steps, length: path)
    }

    /// Parçanın her günkü en yüksek hızı ve anı. Hız iki yarıda da sürmüş
    /// olmalıdır: tek noktanın sıçraması hız sayılmaz.
    private static func peaks(_ p: [GPXReader.Point], _ cal: Calendar, skip: (Double, Double?) -> Bool) -> [(Double, Double)] {
        var out: [(Double, Double)] = [], j = 0, to = -Double.infinity, from = Double.infinity
        for i in p.indices {
            guard let a = p[i].t else { continue }
            j = max(j, min(i + 2, p.count - 1))
            while j < p.count - 1, (p[j].t ?? a) - a < window { j += 1 }
            guard j > i, let b = p[j].t, b - a >= window, b - a <= 600 else { continue }
            func speed(_ x: Int, _ y: Int) -> Double {
                guard let s = p[x].t, let e = p[y].t, e > s else { return .infinity }
                return meters(p[x].lat, p[x].lon, p[y].lat, p[y].lon) / (e - s)
            }
            var v = speed(i, j)
            if a >= from, a < to, let l = out.last, v <= l.0 { continue }
            if j - i > 1 {
                var m = i + 1
                while m < j - 1, (p[m].t ?? a) - a < (b - a) / 2 { m += 1 }
                v = min(v, speed(i, m), speed(m, j))
            }
            guard v <= Clean.ground, v > 0, !skip(v, a) else { continue }
            if a < from || a >= to {
                guard let d = cal.dateInterval(of: .day, for: Date(timeIntervalSince1970: a)) else { continue }
                from = d.start.timeIntervalSince1970
                to = d.end.timeIntervalSince1970
                out.append((v, a))
            } else if v > out[out.count - 1].0 { out[out.count - 1] = (v, a) }
        }
        return out
    }

    private struct Step { let at, d, dt: Double; let ele, t: Double? }

    private static func sampled(_ s: [Step], length: Double) -> [Sample] {
        guard length > 100 else { return [] }
        let step = length / Double(samples)
        var out: [Sample] = [], i = 0
        for k in 0..<samples {
            let end = k == samples - 1 ? .infinity : Double(k + 1) * step
            let from = i
            var d = 0.0, dt = 0.0, sum = 0.0, n = 0.0, at = 0.0, count = 0.0
            while i < s.count, s[i].at <= end {
                d += s[i].d; dt += s[i].dt; at += s[i].at; count += 1
                if let e = s[i].ele { sum += e; n += 1 }
                i += 1
            }
            guard count > 0 else { continue }
            // Parçanın yolca ortasındaki adımın saati: arada durulduysa ortalama saat hiçbir yere denk gelmezdi.
            let mid = at / count, t = s[from..<i].min { abs($0.at - mid) < abs($1.at - mid) }?.t
            out.append(Sample(km: (at / count / 10).rounded() / 100, ele: n > 0 ? (sum / n).rounded() : nil, speed: dt > 0 ? (d / dt * 36).rounded() / 10 : nil, t: t?.rounded()))
        }
        return out
    }
}

extension GPXReader {
    public func detail(timeZone: TimeZone = .current) -> TrackDetail {
        let pieces = Clean.pieces(segments)
        var d = TrackDetail(pieces: pieces, timeZone: timeZone)
        let l = pieces.map { Self.outline($0.points, Self.fine) }.filter { $0.count >= 4 }
        if !l.isEmpty, l.reduce(0, { $0 + $1.count }) <= 60_000 { d.lines = l }
        return d
    }
}
